"""Offline contract test with the real Serasa OS packager and concrete frame reader."""
import json
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
OS = (Path(sys.argv[1]) if len(sys.argv) > 1 else HERE.parent / 'serasa-os') / 'scripts'
RUBY = HERE / 'scripts' / 'strfast_sketchup.rb'
DEMO = HERE / 'references' / 'frame.json'


def check():
    with tempfile.TemporaryDirectory() as name:
        root = Path(name)
        report = json.loads(subprocess.check_output(['ruby', RUBY, DEMO]))
        elements, meshes = [], []

        def solid(attrs, box):
            # Simulate Core's model_elements + per-element mesh, world cm.
            dims = sorted([(box[i+3]-box[i])/100 for i in range(3)], reverse=True)
            code = attrs['kode']
            elements.append(dict(attrs, bbox=box, dims=dims, vol=dims[0]*dims[1]*dims[2], nama=code))
            points = [[box[i+3*((k >> i) & 1)] for i in range(3)] for k in range(8)]
            faces = [(0,2,3,1),(4,5,7,6),(0,1,5,4),(2,6,7,3),(0,4,6,2),(1,3,7,5)]
            mesh = [x for a,b,c,d in faces for k in (a,b,c,a,c,d) for x in points[k]]
            meshes.append(dict(k=code, p=mesh, mat='Beton', c=[180,180,180]))

        for r in report['placement']:
            x,y = zip(*r['xy'])
            z0,z1 = r['z']
            box = [n/10 for n in [min(x),min(y),z0,max(x),max(y),z1]]
            solid({k:r[k] for k in ('kode','level','tipe','disiplin','ruang','fase')}, box)
        for i, x in enumerate((-3.5,400)):
            solid(dict(kode=f'PD-{i}', level='L000', tipe='PD-1', disiplin='STR'),
                  [x-40,-40,-40,x+40,40,0])
        for file, obj in [('model_elements',dict(elements=elements)), ('model3d',dict(meshes=meshes)),
                          ('struktur_desain',dict(bahan={},lokasi={}))]:
            (root / (file + '.json')).write_text(json.dumps(obj))
        subprocess.run([sys.executable, OS / 'paket.py', root], check=True)
        rows = root / 'viewport' / 'elemen.json'
        audit = subprocess.check_output(['ruby',RUBY,DEMO,'--audit',rows])
        assert json.loads(audit)['os_verified'] == 3
        subprocess.run([sys.executable, OS / 'rangka_beton.py', root], check=True)
        frame = json.loads((root / 'struktur.json').read_text())
        assert len(frame['tumpuan']) == 2
        assert {b['e'] for b in frame['batang'] if b['g'] == 'kolom'} == {0,1}
        beams = [b for b in frame['batang'] if b['g'] == 'balok']
        assert {b['e'] for b in beams} == {2}
        nodes = {b[k] for b in beams for k in ('a','b')}
        axis = sorted(frame['simpul'][n] for n in nodes)
        assert [axis[0],axis[-1]] == [[-3.5,0,320],[400,0,320]]
        command = ['ruby',RUBY,DEMO,'--audit',rows,'--frame',root/'struktur.json']
        assert json.loads(subprocess.check_output(command))['frame_checked']
        frame['batang'].remove(beams[0])
        (root/'struktur.json').write_text(json.dumps(frame))
        rejected = subprocess.run(command, capture_output=True, text=True)
        assert rejected.returncode and 'sambungan rangka hilang' in rejected.stderr
        print('OK: 3 kode, 2 kolom, 1 balok, 2 tumpuan, posisi simpul cocok')


if __name__ == '__main__':
    check()
