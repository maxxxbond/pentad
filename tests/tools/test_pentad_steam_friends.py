import sys
import tempfile
import unittest
import urllib.error
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools'))
import pentad_steam_friends as friends  # noqa: E402

KEY = '0123456789ABCDEF0123456789ABCDEF'
ME = '76561198000000001'


class SteamFriendsTest(unittest.TestCase):
    def test_the_key_must_look_like_one(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'steam-api-key'
            self.assertEqual(friends.read_key(path), '')
            path.write_text(KEY + '\n')
            self.assertEqual(friends.read_key(path), KEY)
            path.write_text('not a key')
            self.assertEqual(friends.read_key(path), '')

    def test_the_account_signed_in_last(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            (root / 'config').mkdir()
            (root / 'config' / 'loginusers.vdf').write_text(
                '"users"\n{\n "76561198000000002"\n {\n "AccountName" "b"\n "MostRecent" "0"\n "Timestamp" "9"\n }\n'
                ' "76561198000000001"\n {\n "AccountName" "a"\n "MostRecent" "1"\n "Timestamp" "5"\n }\n}\n')
            self.assertEqual(friends.account([root]), ME)

    def test_only_friends_in_a_game_are_listed(self):
        asked = []

        def fetch(url):
            asked.append(url)
            if 'GetFriendList' in url:
                return {'friendslist': {'friends': [{'steamid': '76561198000000003'}, {'steamid': '76561198000000004'}, {'steamid': 'x'}]}}
            return {'response': {'players': [
                {'steamid': '76561198000000003', 'personaname': 'Zed', 'gameextrainfo': 'Counter-Strike 2', 'gameid': '730'},
                {'steamid': '76561198000000004', 'personaname': 'Andriy'},
            ]}}

        result = friends.poll(fetch, KEY, ME)
        self.assertEqual(result, {'ok': True, 'playing': [{'id': '76561198000000003', 'name': 'Zed', 'game': 'Counter-Strike 2', 'appid': '730'}]})
        self.assertEqual(len(asked), 2)
        self.assertIn('steamids=76561198000000003%2C76561198000000004', asked[1])

    def test_problems_are_named(self):
        self.assertEqual(friends.poll(None, '', ME), {'ok': False, 'problem': 'no-key'})
        self.assertEqual(friends.poll(None, KEY, ''), {'ok': False, 'problem': 'no-account'})

        def denied(url):
            raise urllib.error.HTTPError(url, 401, 'Unauthorized', None, None)

        def offline(url):
            raise OSError('no network')

        self.assertEqual(friends.poll(denied, KEY, ME), {'ok': False, 'problem': 'denied'})
        self.assertEqual(friends.poll(offline, KEY, ME), {'ok': False, 'problem': 'offline'})


if __name__ == '__main__':
    unittest.main()
