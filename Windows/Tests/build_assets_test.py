"""Exercise the real build downloader's completeness checks without a network or an audio device."""
from email.message import Message
from io import BytesIO
from pathlib import Path
import hashlib, sys, tempfile, unittest
from unittest.mock import patch
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
import prepare_assets as assets

class Response(BytesIO):
    def __init__(self, data, status, content_range=None, length=None):
        super().__init__(data); self.status=status; self.headers=Message(); self.headers['Content-Type']='application/octet-stream'
        self.headers['Content-Length']=str(len(data) if length is None else length)
        if content_range: self.headers['Content-Range']=content_range
    def geturl(self):return 'https://release-assets.githubusercontent.com/test'

class Transfers(unittest.TestCase):
    def run_transfer(self, root, responses):
        with patch.object(assets.urllib.request,'urlopen',side_effect=responses) as req, patch.object(assets.time,'sleep'):
            file=Path(root)/'payload';assets.download_release('https://github.com/example/test',1,5,file,3)
            return file.read_bytes(),[c.args[0].get_header('Range') for c in req.call_args_list]
    def test_short_range_is_retried_from_same_offset(self):
        with tempfile.TemporaryDirectory() as root:
            data,reqs=self.run_transfer(root,[Response(b'abc',206,'bytes 0-2/5'),Response(b'd',206,'bytes 3-4/5',2),Response(b'de',206,'bytes 3-4/5')]);self.assertEqual(data,b'abcde');self.assertEqual(reqs,['bytes=0-2','bytes=3-4','bytes=3-4'])
    def test_complete_200_on_first_request(self):
        with tempfile.TemporaryDirectory() as root:self.assertEqual(self.run_transfer(root,[Response(b'abcde',200)])[0],b'abcde')
    def test_misaligned_range_and_changed_total(self):
        for header in ['bytes 1-3/5','bytes 0-2/8']:
            with self.subTest(header=header),tempfile.TemporaryDirectory() as root,self.assertRaises(ValueError):self.run_transfer(root,[Response(b'abc',206,header) for _ in range(3)])
    def test_bad_digest_does_not_replace_cache(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp);f=root/'archive';f.write_bytes(b'old');sha=hashlib.sha256(b'abcde').hexdigest()
            with patch.object(assets.urllib.request,'urlopen',return_value=Response(b'other',200)),self.assertRaises(ValueError):assets.fetch(root,'archive','https://github.com/example/test',sha,(1,5))
            self.assertEqual(list(root.iterdir()),[f]);self.assertEqual(f.read_bytes(),b'old')
if __name__=='__main__':unittest.main()
