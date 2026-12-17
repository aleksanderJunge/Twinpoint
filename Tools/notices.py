"""Collect redistribution notices for the Go modules linked on each target."""
import os
from pathlib import Path
import subprocess

ROOT=Path(__file__).resolve().parents[1]
modules=set()
for system,arch in [('darwin','arm64'),('darwin','amd64'),('linux','amd64'),('windows','amd64')]:
    names=subprocess.check_output([
        'go','list','-deps','-f',
        '{{if .Module}}{{if .Module.Version}}{{.Module.Path}} {{.Module.Version}} {{.Module.Dir}}{{end}}{{end}}',
        './cmd/twinpoint-link','.'
    ],env=dict(os.environ,GOOS=system,GOARCH=arch,CGO_ENABLED='0'),cwd=ROOT,text=True)
    modules.update(line for line in names.splitlines() if line.strip())

groups={}
for item in sorted(modules):
    module,version,folder=item.split(' ',2)
    root=Path(folder)
    if not (root/'LICENSE').is_file():
        raise RuntimeError('Review notices for '+module)
    for file in [root/'LICENSE',root/'PATENTS',*sorted((root/'LICENSES').glob('*.txt'))]:
        if file.exists():
            body='\n'.join(line.rstrip() for line in file.read_text().strip().splitlines())
            groups.setdefault(body,[]).append(module+' '+version+' / '+str(file.relative_to(root)))
sections=['\n'.join(names)+'\n'+'-'*65+'\n'+body for body,names in groups.items()]
(ROOT/'Resources/Network-Licenses.txt').write_text(
    'Twinpoint 0.3 networking components\n\n'+'\n\n'.join(sections)+'\n')
print('Collected notices for',len(modules),'Go modules')
