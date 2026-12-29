"""End-to-end API tests with a tiny stand-in ONNX model (no real weights needed).

The stand-in averages each colour channel and maps it to 4 classes, so a red photo
is 'rice__blast', a green one 'rice__healthy', a blue one 'cotton__bacterial_blight'.
"""
import importlib, io, json, os, sys
from pathlib import Path

import numpy as np
import onnx
import pytest
from onnx import TensorProto, helper
from PIL import Image

LABELS = ['cotton__bacterial_blight', 'cotton__healthy_leaf', 'rice__blast', 'rice__healthy']


def make_bundle(d: Path):
    W = np.array([[0, 0, 20, 0],      # R -> rice__blast
                  [0, 6, 0, 20],      # G -> rice__healthy (and a little cotton healthy)
                  [20, 0, 0, 0]],     # B -> cotton__bacterial_blight
                 dtype=np.float32) / 255.0 * 4
    g = helper.make_graph(
        [helper.make_node('ReduceMean', ['pixels', 'axes'], ['m'], keepdims=0),
         helper.make_node('MatMul', ['m', 'W'], ['z']),
         helper.make_node('Softmax', ['z'], ['probs'], axis=1)],
        'standin',
        [helper.make_tensor_value_info('pixels', TensorProto.FLOAT, [1, 3, 300, 300])],
        [helper.make_tensor_value_info('probs', TensorProto.FLOAT, [1, 4])],
        [helper.make_tensor('W', TensorProto.FLOAT, W.shape, W.flatten()),
         helper.make_tensor('axes', TensorProto.INT64, [2], [2, 3])])
    m = helper.make_model(g, opset_imports=[helper.make_opsetid('', 18)])
    m.ir_version = 9
    onnx.save(m, d / 'app_model.onnx')
    (d / 'labels.txt').write_text('\n'.join(LABELS) + '\n', encoding='utf-8')
    (d / 'app_config.json').write_text(json.dumps({
        'input': {'shape': [1, 300, 300, 3]}, 'reject_below_confidence': 0.70,
        'split_id': 'test-model', 'metrics': {'accuracy': 99.0}}), encoding='utf-8')


def jpeg(rgb, size=(400, 300)):
    b = io.BytesIO()
    Image.new('RGB', size, rgb).save(b, 'JPEG')
    return b.getvalue()


@pytest.fixture()
def client(tmp_path, monkeypatch):
    return _client(tmp_path, monkeypatch)


def _client(tmp_path, monkeypatch):
    make_bundle(tmp_path)
    monkeypatch.setenv('MODEL_DIR', str(tmp_path))
    monkeypatch.setenv('DATA_DIR', str(tmp_path / 'data'))
    monkeypatch.setenv('EXPERT_TOKEN', 'secret-expert')
    monkeypatch.setenv('RATE_PER_MIN', '1000')
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
    import app.main as main
    importlib.reload(main)
    from fastapi.testclient import TestClient
    return TestClient(main.app)


def test_health_and_meta(client):
    assert client.get('/health').json()['status'] == 'ok'
    m = client.get('/api/v1/meta').json()
    assert [c['id'] for c in m['crops']] == ['cotton', 'rice']
    assert m['reject_below'] == 0.70 and len(m['classes']) == 4


def test_disease_verdict_and_advice(client):
    r = client.post('/api/v1/diagnose', files={'image': ('leaf.jpg', jpeg((250, 10, 10)), 'image/jpeg')},
                    data={'lang': 'bn'}).json()
    assert r['verdict'] == 'disease' and r['top'][0]['label'] == 'rice__blast'
    assert r['case_id'] and r['access_key']


def test_healthy_is_not_called_disease(client):
    r = client.post('/api/v1/diagnose', files={'image': ('leaf.jpg', jpeg((10, 250, 10)), 'image/jpeg')}).json()
    assert r['verdict'] == 'healthy' and r['advice'] is None


def test_grey_photo_is_not_sure(client):
    r = client.post('/api/v1/diagnose', files={'image': ('x.jpg', jpeg((128, 128, 128)), 'image/jpeg')}).json()
    assert r['verdict'] == 'not_sure'


def test_crop_filter_and_wrong_crop(client):
    red = jpeg((250, 10, 10))
    r = client.post('/api/v1/diagnose', files={'image': ('x.jpg', red, 'image/jpeg')}, data={'crop': 'cotton'}).json()
    assert r['verdict'] == 'wrong_crop' and r['crop_mass'] < 0.3
    r = client.post('/api/v1/diagnose', files={'image': ('x.jpg', red, 'image/jpeg')}, data={'crop': 'rice'}).json()
    assert r['verdict'] == 'disease' and all(t['label'].startswith('rice__') for t in r['top'])
    assert client.post('/api/v1/diagnose', files={'image': ('x.jpg', red, 'image/jpeg')},
                       data={'crop': 'banana'}).status_code == 422


def test_rejects_non_images_and_big_uploads(client, monkeypatch):
    assert client.post('/api/v1/diagnose', files={'image': ('x.jpg', b'not an image', 'image/jpeg')}).status_code == 415
    import app.main as main
    monkeypatch.setattr(main, 'MAX_UPLOAD', 1000)
    assert client.post('/api/v1/diagnose', files={'image': ('x.jpg', jpeg((1, 2, 3), (800, 800)), 'image/jpeg')}).status_code == 413


def test_exif_rotation_is_applied():
    from app import engine
    im = Image.new('RGB', (40, 20), (255, 0, 0))
    im.paste((0, 0, 255), (20, 0, 40, 20))          # left red, right blue
    exif = Image.Exif(); exif[0x0112] = 6            # "rotate 90 CW to view"
    b = io.BytesIO(); im.save(b, 'JPEG', exif=exif)
    x = engine.preprocess(b.getvalue(), 30, nchw=False)[0]
    assert x[2, 15, 0] > 200 and x[27, 15, 2] > 200  # red on top, blue at the bottom after rotation


def test_farmer_expert_thread(client):
    r = client.post('/api/v1/diagnose', files={'image': ('leaf.jpg', jpeg((250, 10, 10)), 'image/jpeg')}).json()
    cid, key = r['case_id'], r['access_key']
    assert client.post(f'/api/v1/cases/{cid}/messages', json={'body': 'Is this blast?'},
                       headers={'X-Case-Key': 'wrong'}).status_code == 404
    assert client.post(f'/api/v1/cases/{cid}/messages', json={'body': 'Is this blast?'},
                       headers={'X-Case-Key': key}).status_code == 200
    assert client.get('/api/v1/expert/cases').status_code == 401
    open_ = client.get('/api/v1/expert/cases', headers={'Authorization': 'Bearer secret-expert'}).json()
    assert [c['id'] for c in open_] == [cid] and 'access_key' not in open_[0] and 'client_id' not in open_[0]
    client.post(f'/api/v1/expert/cases/{cid}/reply', json={'body': 'Yes. Drain the field for 3 days.'},
                headers={'Authorization': 'Bearer secret-expert'})
    msgs = client.get(f'/api/v1/cases/{cid}/messages', headers={'X-Case-Key': key}).json()
    assert [m['sender'] for m in msgs] == ['farmer', 'expert']
    assert client.get('/api/v1/expert/cases', headers={'Authorization': 'Bearer secret-expert'}).json() == []


def test_several_photos_feedback_and_delete(client):
    red = jpeg((250, 10, 10))
    files = [('image', ('a.jpg', red, 'image/jpeg')), ('image', ('b.jpg', red, 'image/jpeg'))]
    r = client.post('/api/v1/diagnose', files=files, data={'district': 'Rangpur'}).json()
    assert r['verdict'] == 'disease'
    four = [('image', (f'{k}.jpg', red, 'image/jpeg')) for k in range(4)]
    assert client.post('/api/v1/diagnose', files=four).status_code == 422
    cid, key = r['case_id'], r['access_key']
    h = {'X-Case-Key': key}
    assert client.post(f'/api/v1/cases/{cid}/feedback', json={'correct': False, 'true_label': 'rice__brown_spot'},
                       headers=h).json() == {'ok': True}
    import app.main as main
    c = main._store.case(cid)
    assert c['feedback_correct'] == 0 and c['feedback_label'] == 'rice__brown_spot' and c['district'] == 'Rangpur'
    assert c['latency_ms'] is not None
    assert client.delete(f'/api/v1/cases/{cid}', headers={'X-Case-Key': 'nope'}).status_code == 404
    assert client.delete(f'/api/v1/cases/{cid}', headers=h).json() == {'deleted': cid}
    assert client.get(f'/api/v1/cases/{cid}', headers=h).status_code == 404


def test_expert_desk_page_is_served(client):
    r = client.get('/expert')
    assert r.status_code == 200 and 'Expert desk' in r.text


def test_shared_advice_reaches_every_crop():
    from app.knowledge import Knowledge
    kb = Knowledge()
    # tomato and papaya have no dry_leaf entry of their own, so both use '*__dry_leaf'
    assert kb.advice('tomato__dry_leaf', 'bn')['steps'] == kb.advice('papaya__dry_leaf', 'bn')['steps']
    assert kb.name('tomato__dry_leaf', 'en') == kb.diseases['*__dry_leaf']['name_en']
    # an exact entry beats the shared one
    assert kb.name('zucchini__downy_mildew', 'en') == kb.diseases['zucchini__downy_mildew']['name_en'] != kb.diseases['*__downy_mildew']['name_en']
    assert kb.advice('rice__healthy', 'bn') is None
    assert kb.name('rice__healthy', 'bn') == 'সুস্থ পাতা'


def test_serves_web_app_and_apk_without_hiding_the_api(tmp_path, monkeypatch):
    web = tmp_path / 'web'
    web.mkdir()
    (web / 'index.html').write_text('<title>Leaf Doctor web</title>', encoding='utf-8')
    (web / 'leaf-doctor.apk').write_bytes(b'PK-not-really')
    monkeypatch.setenv('WEB_DIR', str(web))
    c = _client(tmp_path, monkeypatch)
    assert 'Leaf Doctor web' in c.get('/').text
    assert c.get('/leaf-doctor.apk').headers['content-type'] == 'application/vnd.android.package-archive'
    (web / 'leaf-doctor.apk').unlink()
    away = _client(tmp_path, monkeypatch).get('/leaf-doctor.apk', follow_redirects=False)
    assert away.status_code == 307 and '/releases/latest/download/' in away.headers['location']      # not in the repository
    assert c.get('/health').json()['status'] == 'ok'          # API routes still win
    assert c.get('/expert').status_code == 200
    # browsers must re-check the app's files, and an old Flutter service worker is replaced by one that removes itself
    assert c.get('/').headers['cache-control'] == 'no-cache'
    assert 'no-cache' not in c.get('/api/v1/meta').headers.get('cache-control', '')
    (web / 'flutter_service_worker.js').write_text('/* the build caching worker */', encoding='utf-8')
    sw = c.get('/flutter_service_worker.js?v=1234')
    assert sw.status_code == 200 and 'unregister()' in sw.text and 'javascript' in sw.headers['content-type']


def test_keep_awake_runs_only_on_a_host_with_a_public_address(tmp_path, monkeypatch):
    import threading
    monkeypatch.delenv('KEEP_AWAKE_URL', raising=False)
    monkeypatch.delenv('RENDER_EXTERNAL_URL', raising=False)
    _client(tmp_path, monkeypatch)
    assert not any(t.name == 'keep-awake' for t in threading.enumerate())
    monkeypatch.setenv('RENDER_EXTERNAL_URL', 'https://example.onrender.com/')
    _client(tmp_path, monkeypatch)
    import app.main as main
    assert main.KEEP_AWAKE_URL == 'https://example.onrender.com'
    assert any(t.name == 'keep-awake' and t.daemon for t in threading.enumerate())


def test_a_crop_can_demand_more_confidence():
    # other teams' rice photos were still answered wrongly at 0.99, so rice needs 0.999 (app_config reject_below_by_crop)
    import os, sys
    sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    from app import engine
    labels = ['rice__blast', 'rice__healthy', 'mango__anthracnose']
    assert engine.decide(labels, [0.995, 0.004, 0.001], 0.99)['verdict'] == 'disease'
    assert engine.decide(labels, [0.995, 0.004, 0.001], 0.99, reject_by_crop={'rice': 0.999})['verdict'] == 'not_sure'
    assert engine.decide(labels, [0.001, 0.004, 0.995], 0.99, reject_by_crop={'rice': 0.999})['verdict'] == 'disease'


def _wait(cond, s=5.0):
    import time
    t0 = time.time()
    while not cond() and time.time() - t0 < s:
        time.sleep(0.05)
    return cond()


def test_expert_labels_farmer_photos_most_useful_first_and_exports_them(client):
    import zipfile
    H = {'Authorization': 'Bearer secret-expert'}
    a = client.post('/api/v1/diagnose', files={'image': ('a.jpg', jpeg((200, 30, 30)), 'image/jpeg')}, data={'crop': 'rice'}).json()
    b = client.post('/api/v1/diagnose', files={'image': ('b.jpg', jpeg((30, 200, 30)), 'image/jpeg')}, data={'crop': 'rice'}).json()
    client.post(f"/api/v1/cases/{b['case_id']}/feedback", headers={'X-Case-Key': b['access_key']}, json={'correct': False})
    assert client.get('/api/v1/expert/queue').status_code == 401
    q = client.get('/api/v1/expert/queue', headers=H).json()
    assert [c['id'] for c in q['cases']] == [b['case_id'], a['case_id']]       # the farmer said "wrong": first
    assert not {'image_path', 'access_key', 'client_id'} & q['cases'][0].keys()   # a resend with client_id gets the key
    assert client.get(q['cases'][0]['photo'], headers=H).headers['content-type'] == 'image/jpeg'
    assert client.get(q['cases'][0]['photo']).status_code == 401
    bad = client.post(f"/api/v1/expert/cases/{a['case_id']}/label", headers=H, json={'label': 'Rice blast!'})
    assert bad.status_code == 422
    assert client.post('/api/v1/expert/cases/nope/label', headers=H, json={'label': 'rice__blast'}).status_code == 404
    r = client.post(f"/api/v1/expert/cases/{a['case_id']}/label", headers=H, json={'label': 'rice__blast'}).json()
    assert r == {'id': a['case_id'], 'label': 'rice__blast', 'pushed': False}
    client.post(f"/api/v1/expert/cases/{b['case_id']}/label", headers=H, json={'label': 'unusable'})
    q = client.get('/api/v1/expert/queue', headers=H).json()
    assert q['cases'] == [] and q['labelled'] == {'rice__blast': 1, 'unusable': 1}
    z = zipfile.ZipFile(io.BytesIO(client.get('/api/v1/expert/export.zip', headers=H).content))
    assert sorted(z.namelist()) == ['leaf_doctor_farmer_photos/labels.csv',
                                    f"leaf_doctor_farmer_photos/rice__blast/{a['case_id']}.jpg"]
    table = z.read('leaf_doctor_farmer_photos/labels.csv').decode()
    assert a['case_id'] in table and b['case_id'] in table and 'unusable' in table


def test_labelled_photo_is_copied_to_hugging_face(tmp_path, monkeypatch):
    import types
    calls = []

    class FakeApi:
        def __init__(self, token):
            assert token == 'hf_test'

        def upload_file(self, path_or_fileobj, path_in_repo, repo_id, repo_type, commit_message):
            assert repo_type == 'dataset' and os.path.exists(path_or_fileobj)
            calls.append(('up', path_in_repo, repo_id))

        def delete_file(self, path, repo_id, repo_type, commit_message):
            calls.append(('del', path, repo_id))

    fake = types.ModuleType('huggingface_hub')
    fake.HfApi = FakeApi
    monkeypatch.setitem(sys.modules, 'huggingface_hub', fake)
    monkeypatch.setenv('FARMER_HF_REPO', 'me/farmer-photos')
    monkeypatch.setenv('HF_TOKEN', 'hf_test')
    c = _client(tmp_path, monkeypatch)
    H = {'Authorization': 'Bearer secret-expert'}
    cid = c.post('/api/v1/diagnose', files={'image': ('a.jpg', jpeg((200, 30, 30)), 'image/jpeg')}).json()['case_id']
    assert c.post(f'/api/v1/expert/cases/{cid}/label', headers=H, json={'label': 'rice__blast'}).json()['pushed']
    assert _wait(lambda: ('up', f'rice__blast/{cid}.jpg', 'me/farmer-photos') in calls)
    c.post(f'/api/v1/expert/cases/{cid}/label', headers=H, json={'label': 'rice__healthy'})       # relabel moves it
    assert _wait(lambda: ('del', f'rice__blast/{cid}.jpg', 'me/farmer-photos') in calls
                 and ('up', f'rice__healthy/{cid}.jpg', 'me/farmer-photos') in calls)
    c.post(f'/api/v1/expert/cases/{cid}/label', headers=H, json={'label': 'unusable'})             # and removes it
    assert _wait(lambda: ('del', f'rice__healthy/{cid}.jpg', 'me/farmer-photos') in calls)
    assert sum(x[0] == 'up' for x in calls) == 2
    # the farmer deletes a labelled check: its dataset copy goes with it
    r = c.post('/api/v1/diagnose', files={'image': ('b.jpg', jpeg((200, 30, 30)), 'image/jpeg')}).json()
    c.post(f'/api/v1/expert/cases/{r["case_id"]}/label', headers=H, json={'label': 'rice__blast'})
    assert _wait(lambda: ('up', f'rice__blast/{r["case_id"]}.jpg', 'me/farmer-photos') in calls)
    assert c.delete(f'/api/v1/cases/{r["case_id"]}', headers={'X-Case-Key': r['access_key']}).status_code == 200
    assert _wait(lambda: ('del', f'rice__blast/{r["case_id"]}.jpg', 'me/farmer-photos') in calls)
    # and so does one deleted by its client_id (its answer never reached the phone)
    r = c.post('/api/v1/diagnose', files={'image': ('c.jpg', jpeg((200, 30, 30)), 'image/jpeg')},
               data={'client_id': '5e' * 16}).json()
    c.post(f'/api/v1/expert/cases/{r["case_id"]}/label', headers=H, json={'label': 'rice__blast'})
    assert _wait(lambda: ('up', f'rice__blast/{r["case_id"]}.jpg', 'me/farmer-photos') in calls)
    assert c.delete(f'/api/v1/cases/by-client/{"5e" * 16}').status_code == 200
    assert _wait(lambda: ('del', f'rice__blast/{r["case_id"]}.jpg', 'me/farmer-photos') in calls)


def test_a_check_sent_again_is_the_same_case(client, tmp_path):
    """The phone gave up waiting (the server still got it) and sends the check again: one case, one photo."""
    send = lambda cid: client.post('/api/v1/diagnose', files={'image': ('a.jpg', jpeg((250, 10, 10)), 'image/jpeg')},
                                   data={} if cid is None else {'client_id': cid})
    a, b = send('0f' * 16).json(), send('0f' * 16).json()
    assert (a['case_id'], a['access_key']) == (b['case_id'], b['access_key']) and b['verdict'] == 'disease'
    assert len(list((tmp_path / 'data' / 'cases').glob('*.jpg'))) == 1
    assert send('ab' * 16).json()['case_id'] != a['case_id']
    assert send(None).json()['case_id'] != send(None).json()['case_id']   # older apps send none: new cases as before
    assert send('ABC').status_code == 422                                   # only 32 hex: a guessable id is refused
    h = {'X-Case-Key': a['access_key']}
    assert client.delete(f'/api/v1/cases/{a["case_id"]}', headers=h).status_code == 200
    assert send('0f' * 16).json()['case_id'] != a['case_id']               # deleted: a resend is a new case


def test_a_check_deleted_on_the_phone_before_its_answer_came_back(client, tmp_path):
    """The phone gave up waiting, so it has no key, and the farmer deleted the check: its client_id deletes the copy,
    and an upload of it still on its way is refused, so no copy is left that no one can delete."""
    thumbs = lambda: len(list((tmp_path / 'data' / 'cases').glob('*.jpg')))
    send = lambda cid: client.post('/api/v1/diagnose', files={'image': ('a.jpg', jpeg((250, 10, 10)), 'image/jpeg')},
                                   data={'client_id': cid})
    a = send('1a' * 16).json()
    client.post(f"/api/v1/cases/{a['case_id']}/messages", json={'body': 'blast?'}, headers={'X-Case-Key': a['access_key']})
    assert thumbs() == 1
    assert client.delete(f"/api/v1/cases/by-client/{'1a' * 16}").json() == {'forgotten': '1a' * 16}
    assert client.get(f"/api/v1/cases/{a['case_id']}", headers={'X-Case-Key': a['access_key']}).status_code == 404
    assert thumbs() == 0 and client.get('/api/v1/expert/cases', headers={'Authorization': 'Bearer secret-expert'}).json() == []
    assert send('1a' * 16).status_code == 410 and thumbs() == 0            # the upload that was still on its way
    assert client.delete(f"/api/v1/cases/by-client/{'1a' * 16}").status_code == 200   # again: same answer
    assert client.delete(f"/api/v1/cases/by-client/{'2b' * 16}").status_code == 200   # never arrived: kept out too
    assert send('2b' * 16).status_code == 410 and thumbs() == 0
    assert send('3c' * 16).status_code == 200 and thumbs() == 1            # other checks are not touched
    assert client.delete('/api/v1/cases/by-client/ABC').status_code == 422


def test_between_the_two_limits_a_disease_is_probable_but_never_health():
    from app import engine
    labels = ['rice__brown_spot', 'rice__healthy', 'mango__healthy']
    ask = lambda p, **k: engine.decide(labels, p, 0.78, likely_from=0.5, **k)['verdict']
    assert ask([0.8, 0.1, 0.1]) == 'disease' and ask([0.6, 0.3, 0.1]) == 'likely' and ask([0.45, 0.35, 0.2]) == 'not_sure'
    assert ask([0.3, 0.6, 0.1]) == 'not_sure'                                     # "probably healthy" is never said
    assert ask([0.6, 0.3, 0.1], likely_by_crop={'rice': 0.7}) == 'not_sure'       # a crop has its own limit
    assert ask([0.1, 0.3, 0.6], reject_by_crop={'mango__healthy': 0.6}) == 'healthy'      # and so has one class
    assert engine.decide(labels, [0.6, 0.3, 0.1], 0.78)['verdict'] == 'not_sure'  # old config file: as before
    assert engine.decide(labels, [0.78302, 0.2, 0.01698], 0.7830172)['verdict'] == 'disease'      # not rounded first: as on the phone


def test_odd_photos_cannot_take_the_server_down(client):
    import numpy as np
    from PIL import Image
    from app import engine, vein
    def file(size, kind, **k):
        b = io.BytesIO(); Image.new('RGB' if kind == 'JPEG' else 'L', size, 90).save(b, kind, **k); return b.getvalue()
    big = engine.open_photo(file((8000, 6000), 'JPEG', quality=20))
    assert 1024 <= big.height <= 1500      # 48 megapixels: decoded small
    r = client.post('/api/v1/diagnose', files={'image': ('a.png', file((5000, 4000), 'PNG'), 'image/png')})
    assert r.status_code == 415            # 20 megapixels that cannot be decoded small
    for h, w in ((1, 1024), (1024, 1), (2, 1024), (1, 1), (700, 3)):
        rgb = np.random.default_rng(0).integers(0, 255, (h, w, 3), dtype=np.uint8)
        assert vein.view(rgb, vein.blade(rgb, np.ones((80, 80), np.float32)), 256).shape == (512, 256, 3)


def test_rice_photos_go_to_the_rice_model(tmp_path, monkeypatch):
    make_bundle(tmp_path)
    (tmp_path / 'rice').mkdir()
    for f in ('app_model.onnx', 'labels.txt', 'app_config.json'):
        (tmp_path / 'rice' / f).write_bytes((tmp_path / f).read_bytes())
    cfg = json.loads((tmp_path / 'rice' / 'app_config.json').read_text())
    (tmp_path / 'rice' / 'app_config.json').write_text(json.dumps(cfg | {'model_version': 'rice-model'}))
    monkeypatch.setenv('MODEL_DIR', str(tmp_path))
    monkeypatch.setenv('DATA_DIR', str(tmp_path / 'data'))
    import app.main as main
    importlib.reload(main)
    from fastapi.testclient import TestClient
    c = TestClient(main.app)
    ask = lambda rgb, **d: c.post('/api/v1/diagnose', files={'image': ('a.jpg', jpeg(rgb), 'image/jpeg')}, data=d).json()['model_version']
    assert ask((255, 0, 0), crop='rice') == 'rice-model'
    assert ask((255, 0, 0)) == 'rice-model'               # no crop named, but it looks like rice
    assert ask((0, 0, 255)) == ask((0, 0, 255), crop='cotton') == 'test-model'
