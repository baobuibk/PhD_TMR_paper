"""Independent PI output/state oracle for the shared follow-up testbench."""
import csv
import re

def check(directory, text):
    matches=re.findall(r'^\[FOLLOWUP-RESULT\] (.*)$',text,re.M)
    if len(matches)!=1: raise ValueError('Expected one FOLLOWUP-RESULT')
    metrics=dict(re.findall(r'(\w+)=([^ ]+)',matches[0]))
    for line in re.findall(r'^\[FOLLOWUP-INJECT\] (.*)$',text,re.M):
        inj=dict(re.findall(r'(\w+)=([^ ]+)',line))
        if int(inj['pre'],16)^int(inj['post'],16)!=1<<int(inj['bit']):
            raise ValueError('Unconfirmed stored-bit mutation')
    if metrics.get('signature')!='1':
        if metrics.get('outcome')!='BAD_FLASH_LOCKED': raise ValueError('Control signature absent')
        with (directory/'trace.csv').open() as f: trace=list(csv.DictReader(f))
        if not trace or trace[-1]['state']!='4' or trace[-1]['safe']!='1' or trace[-1]['reset']!='1':
            raise ValueError('Bad boot did not remain safely locked')
        return {'signature':False,'outcome':metrics.get('outcome')}
    expected=[];integral=0
    for i in range(32):
        error=220-(180+(i*7)%50)
        integral=min(128,max(-128,integral+error))
        expected.append(min(255,max(0,3*error+integral)))
    lines=(directory/'control.sig').read_text().splitlines()
    if len(lines)!=33:raise ValueError('Control signature length')
    for i,line in enumerate(lines[:32]):
        cols=line.split()
        if int(cols[0])!=i or [int(v,16) for v in cols[1:]]!=[expected[i]]*3+[0x55aa33cc]*3:
            raise ValueError('Control signature sample '+str(i))
    checksum=sum((i+1)*v for i,v in enumerate(expected))
    if [int(v,16) for v in lines[-1].split()[1:]]!=[checksum]*3:raise ValueError('Control checksum')
    with (directory/'gpio.csv').open() as f:gpio=list(csv.DictReader(f))
    boot=max(int(row['boot']) for row in gpio)
    gpio=[r for r in gpio if int(r['boot'])==boot]
    if len(gpio)!=32:raise ValueError('Expected 32 actuator commands')
    for i,row in enumerate(gpio):
        if int(row['index'])!=i or int(row['command'])!=expected[i] or int(row['pad'])!=expected[i]:
            raise ValueError('Actuator sample '+str(i))
    if not 0<int(metrics['response'])<=int(metrics['deadline']):raise ValueError('Control deadline')
    return dict(signature=True,checksum=checksum,commands=32,response=int(metrics['response']),outcome=metrics.get('outcome'))
