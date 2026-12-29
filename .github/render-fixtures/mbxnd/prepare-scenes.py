import sys,json,shutil,subprocess
from pathlib import Path
base=Path('/tmp/mbxnd-051-screenshots')
inputs=base/'inputs';inputs.mkdir(exist_ok=True)
shell=base/'shell'
pdf=inputs/'quarterly-report.pdf'; image=inputs/'wallpaper.jpg'; note=inputs/'meeting-notes.png'
shutil.copy(shell/'quickshell/tests/fixtures/file-tools/pages.pdf',pdf)
shutil.copy(shell/'quickshell/assets/wallpapers/emerald.jpg',image)
subprocess.run(['convert','-size','1000x800','xc:#f3ede4','-font','DejaVu-Sans','-fill','#222222','-pointsize','54','-gravity','northwest','-annotate','+80+70','Meeting notes','-pointsize','35','-annotate','+80+165','Review the next update\nPrepare the release notes\nCheck the installation guide\nShare the final build',str(note)],check=True)
subprocess.run(['pdftoppm','-f','1','-l','1','-singlefile','-scale-to','700','-png',str(pdf),str(inputs/'pdf-preview')],check=True)
def operation(op,p,options):
    r=subprocess.run([sys.executable,str(shell/'tools/pentad_file_tool.py')],input=json.dumps({'operation':op,'inputs':[p.as_uri()],'options':options}),text=True,capture_output=True,check=True)
    data=json.loads(r.stdout);assert data['ok'],data;return data
frame=operation('image.frame',image,{})
ocr=operation('image.ocr',note,{'language':'eng'})
def make(id,p,mime,op,options,result=None,preview=None,pixels=None):
    f={'uri':p.as_uri(),'name':p.name,'mimeType':mime,'kind':'file','sizeBytes':p.stat().st_size}
    return {'toolId':id,'draft':{'files':[f],'actionId':op,'options':options,'result':result},'frame':frame,'previews':{p.as_uri():{'thumbnail':(preview or p).as_uri(),'pixels':pixels}}}
scenes={'pdf':make('pentad.pdf',pdf,'application/pdf','pdf.compress',{'level':'ebook'},preview=inputs/'pdf-preview.png'),'resize':make('pentad.images',image,'image/jpeg','image.resize',{'mode':'side','size':'1280'},pixels={'width':frame['width'],'height':frame['height']}),'ocr':make('pentad.image-text',note,'image/png','image.ocr',{'language':'eng'},result=ocr)}
(base/'scenes.json').write_text(json.dumps(scenes))
print(ocr['summary'])
