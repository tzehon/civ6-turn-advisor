import tempfile
import unittest
from pathlib import Path

from preferences import Preferences


def model(name, speeds):
    return dict(model=name, displayName=name.title(), hidden=False, isDefault=name=='sol',
                defaultReasoningEffort='medium', defaultServiceTier=None,
                supportedReasoningEfforts=[{'reasoningEffort':e} for e in ('low','medium','high')],
                serviceTiers=[dict(id=s,name=s.title()) for s in speeds])


class PreferenceTests(unittest.TestCase):
    def test_defaults_persistence_and_per_model_availability(self):
        with tempfile.TemporaryDirectory() as root:
            path=Path(root)/'preferences.json'
            args=([model('sol',['priority','ultrafast']),model('astra',['priority'])],
                  {'model':'astra','model_reasoning_effort':'high','service_tier':'priority'})
            p=Preferences(path,*args)
            self.assertEqual(p.turn_params(),dict(model='astra',effort='low',serviceTierForTurn='priority'))
            self.assertEqual(p.menu()['effort']['choices'][0]['label'],'Default · High')
            for k,v in [('model','sol'),('speed','ultrafast'),('effort','high')]:
                p.update({'field':k,'value':v})
            p.update({'field':'window','value':dict(x=77,y=84,w=599,h=530)})
            saved=Preferences(path,*args)
            self.assertEqual(saved.window,dict(x=77,y=84,w=599,h=530))
            self.assertEqual(saved.turn_params(),dict(model='sol',effort='high',serviceTierForTurn='ultrafast'))
            saved.update({'field':'model','value':'astra'})
            self.assertEqual(saved.turn_params()['serviceTierForTurn'],'priority')
            self.assertIn('ultrafast unavailable',saved.menu()['speed']['label'])
            with self.assertRaises(ValueError): saved.update({'field':'speed','value':'ultrafast'})
            saved.update({'field':'model','value':'sol'})
            self.assertEqual(saved.turn_params()['serviceTierForTurn'],'ultrafast')
            saved.update({'field':'speed','value':'default'})
            self.assertEqual(saved.turn_params()['serviceTierForTurn'],'default')
            saved.update({'field':'speed','value':''})
            self.assertEqual(saved.turn_params()['serviceTierForTurn'],'priority')
