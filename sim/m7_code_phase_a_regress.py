#!/usr/bin/env python3
import os,sys,json,re,hashlib,shutil,subprocess,shlex,time,csv
from pathlib import Path
S=Path('/home/jjt/axi/sim'); A=S/'m7_code_phase_a'; BUILD=json.loads((A/'build_record.json').read_text()); GATE=json.loads((A/'scope_gate.json').read_text()); PLAN=json.loads((A/'regression_plan.json').read_text())
B=Path(BUILD['BINARY_PATH']); SCHEMA=S/'cov/m7_code_dut_only/schema/dma_phase_a_build_1.vdb/snps/coverage/db'
assert GATE['DUT_ONLY_SCOPE_VALID']==1
assert hashlib.sha256(B.read_bytes()).hexdigest()==BUILD['BINARY_SHA256']
assert hashlib.sha256((S/'dut_only_cm_hier.cfg').read_bytes()).hexdigest()==BUILD['CM_HIER_SHA256']
if (A/'run_records.json').exists():
    raise RuntimeError('Existing baseline retained. Use a fresh experiment directory for another regression.')
(A/'runs').mkdir(exist_ok=True)
records=[]
sentinel=json.loads((A/'sentinel_record.json').read_text());sentinel.update(label='sentinel',scope_valid=1,current_build=True,eligible=True,pass_rule='DMA_FINAL_PASS',log=str(A/'logs/sentinel.log'),command=(A/'sentinel_command.txt').read_text().strip())
records.append(sentinel)
def save():
    (A/'run_records.json').write_text(json.dumps(records,indent=2))
    fields=['label','test','seed','plusargs','functional_status','UVM_ERROR','UVM_FATAL','returncode','current_build','scope_valid','eligible','code_vdb','binary_sha256','pass_rule','log']
    with (S/'m7_code_dut_only_manifest.txt').open('w',newline='') as f:
        w=csv.DictWriter(f,fieldnames=fields,delimiter='\t',extrasaction='ignore');w.writeheader()
        for row in records:
            x=dict(row);x['plusargs']=json.dumps(x['plusargs']);w.writerow(x)
    (A/'pass_vdbs.txt').write_text(''.join(x['code_vdb']+'\n' for x in records if x['eligible']))
save()
for i,item in enumerate(PLAN,1):
    label=item['label'];work=A/'runs'/label;work.mkdir();vdb=S/'cov/m7_code_dut_only/runs'/(label+'.vdb');assert not vdb.exists()
    # Copy only CURRENT BUILD static design/schema; tests are generated fresh.
    for name in ['auxiliary','design','shape']:shutil.copytree(str(SCHEMA/name),str(vdb/'snps/coverage/db'/name))
    log=work/'simulation.log';cmd=[str(B),'+UVM_TESTNAME='+item['test'],'+UVM_VERBOSITY=UVM_LOW','+UVM_MAX_QUIT_COUNT=2','+ntb_random_seed='+str(item['seed']),'-l',str(log),'-cm','line+cond+fsm+branch+tgl+assert','-cm_dir',str(vdb),'-cm_name',label]+item['plusargs']
    command='RES_OPTIONS="attempts:1 timeout:1" '+' '.join(shlex.quote(x) for x in cmd);(work/'command.txt').write_text(command+'\n')
    start=time.time();rc=-1
    try:
        with (work/'console.log').open('w') as f:p=subprocess.run(cmd,cwd=str(work),env=dict(os.environ,RES_OPTIONS='attempts:1 timeout:1'),stdout=f,stderr=subprocess.STDOUT,timeout=600);rc=p.returncode
    except subprocess.TimeoutExpired:rc=124
    text=log.read_text(errors='replace') if log.exists() else ''
    errors=re.findall(r'^UVM_ERROR\s*:\s*(\d+)',text,re.M); fatals=re.findall(r'^UVM_FATAL\s*:\s*(\d+)',text,re.M)
    err=int(errors[-1]) if errors else None;fat=int(fatals[-1]) if fatals else None
    completed=('[TEST_DONE]' in text and '$finish called from file' in text and 'Running test '+item['test']+'...' in text)
    pass_evidence=('[DMA_SCOREBOARD] FINAL PASS' in text)
    if item['pass_rule']=='EXISTING_STRIDE_CHECKS':
        pass_evidence=bool(re.search(r'\[APB_SCOREBOARD\].*mismatches=0',text)) and completed
    tool_error=bool(re.search(r'^(?:Error-|Fatal-)',text,re.M))
    current=hashlib.sha256(B.read_bytes()).hexdigest()==BUILD['BINARY_SHA256']
    data=(vdb/'snps/coverage/db/testdata').exists()
    passed=rc==0 and err==0 and fat==0 and completed and pass_evidence and not tool_error
    row=dict(item,returncode=rc,UVM_ERROR=err,UVM_FATAL=fat,functional_status='PASS' if passed else 'FAIL_OR_NOT_PROVEN',current_build=current,scope_valid=1,eligible=passed and current and data,code_vdb=str(vdb),binary_sha256=BUILD['BINARY_SHA256'],log=str(log),command=command,elapsed_seconds=round(time.time()-start,2),pass_evidence=pass_evidence,normal_completion=completed)
    records.append(row);save();print('[%d/%d] %s %s ERR=%s FATAL=%s %.2fs'%(i,len(PLAN),label,row['functional_status'],err,fat,row['elapsed_seconds']),flush=True)
assert all(x['current_build'] for x in records)
# URG input is the explicit PASS manifest; never glob VDB directories.
cmd=['urg','-full64','-f',str(A/'pass_vdbs.txt'),'-metric','line+cond+branch+tgl+fsm','-report',str(S/'urg_m7_code_dut_only'),'-dbname',str(S/'cov/m7_code_dut_only/official_pass_merge'),'-format','both','-show','ratios','-show','fullhier','-show','constvalues','-show','history','-show','tests']
(A/'official_urg_command.txt').write_text(' '.join(shlex.quote(x) for x in cmd)+'\n')
with (A/'logs/official_urg.console').open('w') as out:p=subprocess.run(cmd,cwd=str(A),stdout=out,stderr=subprocess.STDOUT,timeout=300)
urglog=(A/'logs/official_urg.console').read_text()
ok=p.returncode==0 and 'Error-[' not in urglog and (S/'urg_m7_code_dut_only/modlist.txt').exists()
(A/'regression_completion.json').write_text(json.dumps({'run_count':len(records),'eligible_count':sum(x['eligible'] for x in records),'urg_exit_status':p.returncode,'urg_valid_output':ok},indent=2))
print('MERGE_COMPLETE',ok,'PASS_VDBS',sum(x['eligible'] for x in records),flush=True)
