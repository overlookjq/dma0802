#!/usr/bin/env python3
from pathlib import Path
import re,json,csv,hashlib,collections,gzip,xml.etree.ElementTree as ET
S=Path('/home/jjt/axi/sim');A=S/'m7_code_phase_a';R=S/'urg_m7_code_dut_only'
records=json.loads((A/'run_records.json').read_text());assert len(records)==41 and all(x['eligible'] for x in records)
modules=[]
for l in (R/'modlist.txt').read_text().splitlines():
    t=l.split()
    if len(t)==12 and t[-1] not in ['NAME']:
        row={'module':t[-1],'metrics':{}}
        for j,m in enumerate(['LINE','COND','TOGGLE','FSM','BRANCH']):
            pct,ratio=t[1+2*j:3+2*j];hit,total=map(int,ratio.split('/')) if '/' in ratio else (0,0)
            row['metrics'][m]={'percent':float(pct) if pct!='--' else None,'covered':hit,'total':total}
        modules.append(row)
assert len(modules)==17
active=[m for m in modules if any(v['total'] for v in m['metrics'].values())]
assert set(m['module'] for m in active)=={'dma_top','dma_apb_csr'},'CODE_SCOPE_INVALID'
session=ET.fromstring((R/'session.xml').read_text());metric_map={'Line':'LINE','Cond':'COND','Toggle':'TOGGLE','FSM':'FSM','Branch':'BRANCH'}
totals={}
for m in session.findall('./old_coverage/scope[@type="top"]/metric'):
    if m.get('name') in metric_map:
        hit,total=map(int,m.get('value').split('/'));totals[metric_map[m.get('name')]]={'covered':hit,'total':total,'percent':round(100*hit/total,2) if total else None}
for k in ['LINE','COND','BRANCH']:assert totals[k]['covered']==totals[k]['total']
assert totals['TOGGLE']['total']==5504 and totals['TOGGLE']['covered']==1992
src={n:(S.parent/'rtl'/(n+'.sv')).read_text().splitlines() for n in ['dma_top','dma_apb_csr']}
def line_for(module,signal):
    base=signal.split('[')[0].split('.')[0]
    for i,l in enumerate(src[module],1):
        if not l.lstrip().startswith('//') and re.search(r'\b'+re.escape(base)+r'\b',l):return i
    raise ValueError((module,signal))
def classify(module,signal,up,down):
    base=signal.split('[')[0].split('.')[0]
    # Classifications are evidence triage only, never automatic waivers.
    if base=='pready_o':return ('F','TIED_OFF_OUTPUT','rtl/dma_apb_csr.sv:40 assigns pready_o=1; dma_top connects the same net.','No stimulus action; review structural handling in a later phase.')
    if signal=='reg_off[1:0]':return ('F','CONSTANT_SIGNAL','rtl/dma_apb_csr.sv:43 explicitly concatenates 2\'b00.','No stimulus action; retain denominator unchanged in Phase-A.')
    if base in ['presetn','aresetn']:return ('G','RESET_ONLY_TRANSITION','tb/dma_tb_top.sv:50-57 asserts reset at initialization then deasserts it; URG records 0->1 only.','Review legitimate external reset sequencing later; soft reset is a distinct already-hit path.')
    if signal in ['arid_o[3:2]','awid_o[3:2]','rid_i[3:2]','bid_i[3:2]','arb_rd_id[3:2]','arb_wr_id[3:2]']:
        return ('B','PARAMETER_LIMITED_ID','Four elaborated channels; tb/dma_id_map_checker.sv:71 requires ID<NUM_CH. Upper two bits of the 4-bit channel IDs are outside valid channel numbers. Encrypted implementation body is not visible.','Confirm with FS before any waiver; do not inject invalid channel IDs.')
    if base=='dma_ctrl_r' and signal=='dma_ctrl_r[31:2]':return ('D','RESERVED_BIT','tb/dma_reg_model.sv:11 declares RESERVED[31:2]; RTL:76 stores writes but normal software must preserve reserved fields.','No reserved-bit stimulus; FS review only, no waiver in this phase.')
    if base=='dma_int_msk_r' and signal=='dma_int_msk_r[31:4]':return ('D','RESERVED_BIT','tb/dma_reg_model.sv:16 defines only MASK[3:0]; RTL:235 uses NUM_CH=4 mask bits.','Do not flip reserved mask bits for coverage.')
    if signal=='rresp_i[1:0]':return ('E','KNOWN_FAIL_SCENE_OMITTED','Only PASS runs are merged. Historical R_SLVERR and RD_DECERR logs have UVM_ERROR=2 and no valid error terminal. Pin values themselves are driveable; the missing official contribution is blocked by failed scenes.','Re-evaluate these existing scenes only after defect handling in a future task.')
    if signal=='rd_err[3:0]':return ('H','READ_ERROR_PATH_NEEDS_REVIEW','Historical read-error scenes fail to reach expected CH_STATUS. rd_err is driven by encrypted u_axi_rd; causality and per-channel behavior cannot be established from this baseline.','Review read-error waveform and RTL visibility before assigning E to individual bits.')
    if signal=='fifo_full[3:1]':return ('A','FUNCTIONAL_SIGNAL_NOT_HIT','FIFO full test exercises CH0; URG has both directions on fifo_full[0], neither on channels 1-3. Four equivalent FIFO instances are elaborated.','Assess reuse of the existing legal full-FIFO scene on other channels in a later phase.')
    if signal=='wr_err[3:1]':return ('A','FUNCTIONAL_SIGNAL_NOT_HIT','Production B_SLVERR/WR_DECERR selected runs target CH0; wr_err[0] has both directions, channels 1-3 have neither.','Assess legal production response-error scenes on other channels later.')
    if base in ['rdata_i','wdata_o','fifo_wdata']:
        return ('A','DATA_PATTERN_LIMITED','tb/axi_memory_model.sv:37-39 initializes deterministic source words; RTL datapath has 64 data bits. Missing transitions reflect current data patterns, not reserved data bits.','Review meaningful legal payload patterns in a future phase; do not change BFM or tests now.')
    if base in ['glbl_en','glbl_en_o'] or signal=='dma_ctrl_r[0]':return ('A','FUNCTIONAL_SIGNAL_NOT_HIT','rtl/dma_apb_csr.sv:59,77 implements writable GLBL_EN; runs enable it, but URG has no falling transition.','Review legitimate enable/disable while idle as a later lifecycle test action.')
    if (base in ['csr_ch_cfg','cfg_aclk','ch_cfg_o']) and up=='Yes' and down=='No':
        return ('A','CONFIGURATION_ONE_DIRECTION','rtl/dma_apb_csr.sv:128-134,204-212 exposes defined configuration fields. This bit reaches 1 but never returns to 0 in one run; merging separate tests does not invent an inter-test transition.','Consider only legal idle reconfiguration between meaningful transfers in a later phase.')
    if base in ['arsize_o','awsize_o','arburst_o','awburst_o','wstrb_o']:
        return ('H','SUSPECTED_ARCHITECTURAL_CONSTANT','Signal is constant in all selected tests; driver RTL is encrypted. The BFM requires a full-width size, but a constant observation alone cannot prove DUT architectural unreachability.','Confirm FS fixed SIZE/BURST/strobe semantics; no undefined modes or automatic waiver.')
    if base in ['arlen_o','awlen_o','arb_rd_len','arb_wr_len']:
        return ('H','SUSPECTED_BURST_LIMIT','CSR burst_len is 4 bits (rtl/dma_apb_csr.sv:210); requested length is 8 bits. Exact upper-bit invariance is in encrypted channel/master logic.','Review FS burst-length bound before classifying upper bits as architectural constants.')
    if base in ['paddr_i','araddr_o','awaddr_o','arb_rd_addr','arb_wr_addr']:
        return ('H','ADDRESS_ALIGNMENT_OR_RANGE','Current legal address windows and alignment leave these bits unchanged; tb/dma_ref_model.sv:401-413 rejects setup misalignment. Idle-pin behavior and full FS address reachability still need review.','Distinguish aligned low bits from legal high-address gaps; no forced undefined transactions.')
    return ('H','CONFIGURATION_RANGE_NEEDS_REVIEW','No complete transition in current manifest; source declaration is visible but valid value combinations, timing and encrypted consumers have not been proven for this bit range.','Review FS and waveform before deciding reachable, constant, parameter-disabled or defensive; no waiver.')
classes={'A':'REACHABLE_NOT_HIT','B':'PARAMETER_UNREACHABLE','C':'ARCH_UNREACHABLE','D':'DEFENSIVE_OR_ILLEGAL_PATH','E':'DUT_BUG_BLOCKED','F':'TOOL_OR_COVERAGE_ARTIFACT','G':'RESET_CDC_NOT_HIT','H':'REACHABLE_NEEDS_REVIEW'}
rows=[];module=None;metric=None
for i,l in enumerate((R/'modinfo.txt').read_text().splitlines(),1):
    if l.startswith('Module Instance :'):metric=None
    m=re.match(r'^(\w+) Coverage for Module : (\S+)',l)
    if m:metric,module=m.groups()
    if metric!='Toggle' or module not in src:continue
    vals=re.findall(r'\b(?:Yes|No)\b',l)
    if len(vals)!=3 or vals[0]!='No':continue
    sig=l.split()[0];down,up=vals[1:];ran=re.search(r'\[(\d+):(\d+)\]$',sig);width=abs(int(ran.group(1))-int(ran.group(2)))+1 if ran else 1
    missing=width*((down=='No')+(up=='No'));key,subtype,evidence,action=classify(module,sig,up,down)
    rows.append({'id':'TGL-%03d'%(len(rows)+1),'metric':'TOGGLE','module':module,'file':'rtl/'+module+'.sv','source_line':line_for(module,sig),'signal':sig,'hit_0_to_1':up,'hit_1_to_0':down,'bit_count':width,'missing_bit_directions':missing,'classification':classes[key],'subtype':subtype,'evidence':evidence,'potential_future_action':action,'report_file':'sim/urg_m7_code_dut_only/modinfo.txt','report_line':i})
assert sum(x['missing_bit_directions'] for x in rows)==3512,('LEDGER_COUNT_MISMATCH',sum(x['missing_bit_directions'] for x in rows))
assert len({(x['module'],x['signal']) for x in rows})==len(rows)
with (A/'toggle_hole_ledger.csv').open('w',newline='',encoding='utf-8-sig') as f:w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
(A/'toggle_hole_ledger.json').write_text(json.dumps(rows,indent=2,ensure_ascii=False))
for metric in ['line','cond','branch']:
    (A/(metric+'_holes.csv')).write_text('metric,module,file,source_line,object,hit_state,classification,evidence\n')
summary={key:{'rows':sum(r['classification']==name for r in rows),'missing_bit_directions':sum(r['missing_bit_directions'] for r in rows if r['classification']==name)} for key,name in classes.items()}
result={'scope_valid':True,'active_modules':active,'all_report_modules':modules,'totals':totals,'fsm_status':'ENABLED_NO_EXTRACTED_FSM (0/0, not 0%, not 100%, not NOT_ENABLED)','hole_rows':len(rows),'missing_toggle_bit_directions':3512,'classification_summary':summary,'line_holes':0,'cond_holes':0,'branch_holes':0}
(A/'coverage_analysis.json').write_text(json.dumps(result,indent=2))
# Source/functional semantics have not changed in the VM.
before=json.loads((A/'audit/source_hashes_before.json').read_text());changed=[]
for rel,h in before.items():
    if hashlib.sha256((S.parent/rel).read_bytes()).hexdigest()!=h:changed.append(rel)
assert not changed,changed
(A/'audit/source_immutability_check.json').write_text(json.dumps({'checked_files':len(before),'changed_files':changed,'RTL_TB_UNCHANGED':True},indent=2))
print(json.dumps({'rows':len(rows),'missing_toggle_bit_directions':3512,'classification_summary':summary,'source_files_unchanged':len(before)},indent=2))
