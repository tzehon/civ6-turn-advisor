"""Advisor-only overrides and window placement, separate from Codex and saved games."""
import json
from pathlib import Path

FIELDS = ('model', 'effort', 'speed')
AUTO = ''


class Preferences:
    def __init__(self, path, models, config):
        self.path = Path(path)
        self.models = {m['model']: m for m in models if not m['hidden']}
        if not self.models:
            raise ValueError('No selectable models reported by Codex')
        catalog_default = next((m['model'] for m in self.models.values() if m['isDefault']), next(iter(self.models)))
        self.default_model = config.get('model') if config.get('model') in self.models else catalog_default
        self.config_effort = config.get('model_reasoning_effort')
        self.config_speed = config.get('service_tier')
        # Existing installations used an explicit low-effort override.
        self.values = {'model': AUTO, 'effort': 'low', 'speed': AUTO}
        self.window = None
        if self.path.is_file():
            saved = json.loads(self.path.read_text())
            self.values.update({k: saved[k] for k in FIELDS if isinstance(saved.get(k), str)})
            self.window = self.geometry(saved.get('window'))

    @classmethod
    async def discover(cls, runtime, path):
        models = []
        cursor = None
        while True:
            page = await runtime.call('model/list', {'cursor': cursor, 'limit': 100})
            models.extend(page['data'])
            cursor = page.get('nextCursor')
            if not cursor:
                break
        config = (await runtime.call('config/read', {}))['config']
        return cls(path, models, config)

    @staticmethod
    def geometry(value):
        if isinstance(value, dict) and all(type(value.get(k)) is int for k in ('x','y','w','h')):
            if min(value['x'],value['y']) >= 0 and min(value['w'],value['h']) > 0:
                return {k:value[k] for k in ('x','y','w','h')}
        return None

    def choices(self):
        model = self.models.get(self.values['model'], self.models[self.default_model])
        efforts = [entry['reasoningEffort'] for entry in model['supportedReasoningEfforts']]
        return {
            'model': {key: entry['displayName'] for key, entry in self.models.items()},
            'effort': {effort: effort.title() for effort in efforts},
            'speed': {'default': 'Standard', **{tier['id']: tier['name'] for tier in model['serviceTiers']}},
        }

    def _defaults(self, options):
        model = self.models.get(self.values['model'], self.models[self.default_model])
        effort = self.config_effort
        if effort not in options['effort']:
            effort = model['defaultReasoningEffort']
        speed = self.config_speed
        if speed not in options['speed']:
            speed = model['defaultServiceTier']
        return {
            'model': self.default_model,
            'effort': effort,
            'speed': speed if speed in options['speed'] else 'default',
        }

    def turn_params(self):
        options = self.choices()
        selected = self._defaults(options)
        for field, value in self.values.items():
            if value in options[field]:
                selected[field] = value
        return {
            'model': selected['model'],
            'effort': selected['effort'],
            'serviceTierForTurn': selected['speed'],
        }

    def menu(self):
        options = self.choices()
        defaults = self._defaults(options)
        fields = {}
        for field, labels in options.items():
            saved = self.values[field]
            selected = saved if saved in labels else AUTO
            default = defaults[field]
            default_label = 'Default · ' + labels.get(default, default)
            if saved and selected == AUTO:
                default_label += f' ({saved} unavailable)'

            choices = [{'id': AUTO, 'label': default_label}]
            choices.extend({'id': key, 'label': label} for key, label in labels.items())
            fields[field] = {
                'selected': selected,
                'label': labels.get(selected, default_label),
                'choices': choices,
            }
        return fields

    def update(self, change):
        field, value = change.get('field'), change.get('value')
        if field == 'window':
            geometry = self.geometry(value)
            if geometry is None:
                raise ValueError('Invalid window bounds')
            self.window = geometry
        elif field in FIELDS and isinstance(value,str) and (value==AUTO or value in self.choices()[field]):
            self.values[field] = value
        else:
            raise ValueError('That option is unavailable for the selected model')
        temporary = self.path.with_suffix('.tmp')
        temporary.write_text(json.dumps({**self.values,'window':self.window}))
        temporary.replace(self.path)
