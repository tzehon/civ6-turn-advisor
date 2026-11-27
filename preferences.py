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
        m = self.models.get(self.values['model'], self.models[self.default_model])
        return {
            'model': {k:v['displayName'] for k,v in self.models.items()},
            'effort': {r['reasoningEffort']:r['reasoningEffort'].title() for r in m['supportedReasoningEfforts']},
            'speed': {'default':'Standard', **{s['id']:s['name'] for s in m['serviceTiers']}},
        }

    def defaults(self):
        options = self.choices()
        model = self.models.get(self.values['model'], self.models[self.default_model])
        return dict(model=self.default_model,
                    effort=self.config_effort if self.config_effort in options['effort'] else model['defaultReasoningEffort'],
                    speed=next((s for s in (self.config_speed,model['defaultServiceTier']) if s in options['speed']), 'default'))

    def turn_params(self):
        defaults = self.defaults()
        options = self.choices()
        selected = {k:self.values[k] if self.values[k] in options[k] else defaults[k] for k in FIELDS}
        return {'model':selected['model'], 'effort':selected['effort'], 'serviceTierForTurn':selected['speed']}

    def menu(self):
        options = self.choices()
        default = self.defaults()
        fields = {}
        for k in FIELDS:
            choices = [{'id':AUTO,'label':'Default · '+options[k].get(default[k], default[k])}]
            choices.extend({'id':v,'label':label} for v,label in options[k].items())
            selected = self.values[k] if self.values[k] in options[k] else AUTO
            if self.values[k] and not selected:
                choices[0]['label'] += ' ('+self.values[k]+' unavailable)'
            fields[k] = {'selected':selected,'label':next(c['label'] for c in choices if c['id']==selected),
                         'choices':choices}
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
