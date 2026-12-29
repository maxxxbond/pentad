import json
from pathlib import Path
import subprocess
import sys
import unittest
from unittest.mock import patch, Mock

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools'))
import pentad_routes as routes
sys.path.pop(0)


class DiagnosticTests(unittest.TestCase):
    def setUp(self):
        for target, value in [
            ('shutil.which', lambda key: '/usr/bin/' + key),
            ('trusted_launcher', lambda: True),
            ('os.path.samefile', lambda *_: False),
        ]:
            base, name = target.rsplit('.', 1) if '.' in target else ('', target)
            obj = routes
            for part in filter(None, base.split('.')):
                obj = getattr(obj, part)
            p = patch.object(obj, name, side_effect=value)
            p.start()
            self.addCleanup(p.stop)
        for key, method in [('TAILSCALE_NAMESPACE','exists'), ('TAILSCALE_SOCKET','is_socket')]:
            obj=Mock()
            getattr(obj, method).return_value=True
            obj.__str__=Mock(return_value='/run/pentad-tailscale/tailscaled.sock')
            p=patch.object(routes,key,obj)
            p.start()
            self.addCleanup(p.stop)
        p=patch.object(routes.subprocess,'run')
        self.run=p.start()
        self.addCleanup(p.stop)

    def test_missing_dependencies(self):
        routes.shutil.which.side_effect=lambda key: None if key=='tailscaled' else '/usr/bin/'+key
        self.assertEqual(routes.tailscale_diagnostics(), {'reason':'tailscale-dependencies','missing':['tailscaled']})
        self.run.assert_not_called()

    def test_missing_launcher_service_and_permission(self):
        routes.trusted_launcher.side_effect=lambda: False
        self.assertEqual(routes.tailscale_diagnostics()['reason'],'tailscale-launcher')
        routes.trusted_launcher.side_effect=lambda: True
        routes.TAILSCALE_SOCKET.is_socket.return_value=False
        self.assertEqual(routes.tailscale_diagnostics()['reason'],'tailscale-service')
        self.run.assert_not_called()
        routes.TAILSCALE_SOCKET.is_socket.return_value=True
        self.run.return_value.returncode=1
        self.assertEqual(routes.tailscale_diagnostics()['reason'],'tailscale-permission')
        self.assertEqual(self.run.call_args.args[0],['sudo','-n','-l','--',routes.TAILSCALE_LAUNCHER])

    def status(self, value=None, rc=0):
        self.run.side_effect=[Mock(returncode=0),Mock(returncode=rc,stdout=json.dumps(value))]
        result=routes.tailscale_diagnostics()
        self.assertEqual(self.run.call_args.args[0],
                         ['tailscale','--socket=/run/pentad-tailscale/tailscaled.sock','status','--json'])
        return result

    def test_separate_exit_node_status(self):
        self.assertEqual(self.status({'BackendState':'NeedsLogin'})['reason'],'tailscale-enrollment')
        self.assertEqual(self.status({'BackendState':'Running'})['reason'],'tailscale-exit-node')
        result=self.status({'BackendState':'Running','ExitNodeStatus': {'Online':True,'TailscaleIPs':['100.64.0.2/32']}})
        self.assertTrue(result['exitVerified'])
        for target, expected in [('100.64.0.2',True),('100.64.0.3',False)]:
            status=routes.profile_status(dict(kind='tailscale',target=target),False,result,False,None)
            self.assertEqual(status['ready'],expected)
            self.assertEqual(status['reason'],'' if expected else 'tailscale-exit-node-mismatch')

    def test_status_inaccessible_remains_unverified(self):
        result=self.status(rc=1)
        self.assertFalse(result['exitVerified'])
        self.assertEqual(result['reason'], '')
        # UI reports only local readiness; launcher still enforces the route.
        self.assertTrue(routes.profile_status(dict(kind='tailscale',target='100.64.0.3'),False,result,False,None)['ready'])
