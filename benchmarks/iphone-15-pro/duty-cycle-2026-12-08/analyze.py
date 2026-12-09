import sys, re, json, statistics, collections
from pathlib import Path
from datetime import datetime
import xml.etree.ElementTree as ET

def union(ranges):
    merged = []
    for a,b in sorted(ranges):
        if not merged or a > merged[-1][1]:
            merged.append([a,b])
        else:
            merged[-1][1] = max(merged[-1][1], b)
    return merged

def duration(ranges, left, right):
    return sum(max(0, min(b,right)-max(a,left)) for a,b in ranges)

root=ET.parse(sys.argv[1]).getroot()
refs={}
active=[]
system=[]
events=[]
rows=[]
for node in root:
    columns=[x.findtext('mnemonic') for x in node.findall('schema/col')]
    for row in node.findall('row'):
        for element in row.iter():
            if 'id' in element.attrib:
                refs[element.get('id')]=element
        def value(element):
            return refs.get(element.get('ref'),element)
        tags={x.tag:value(x) for x in row}
        if 'gpu-state' in tags and row[1].tag=='duration' and tags['gpu-state'].text=='Active':
            start=int(value(row[0]).text)/1e9
            end=start+int(value(row[1]).text)/1e9
            if 'gpu-channel-name' not in tags:
                system.append((start,end))
            elif tags['gpu-channel-name'].text=='Compute' and 'Konspekt' in tags['process'].get('fmt',''):
                active.append((start,end))
        if 'start' in columns and 'start-message' in columns:
            elements=dict(zip(columns,map(value,row)))
            if 'Model inference' in elements['name'].get('fmt',''):
                events.append([int(elements[k].text)/1e9 for k in ('start','duration')])
for line in Path(sys.argv[2]).read_text().splitlines():
    if 'KONSPEKT_BENCH run=' in line:
        rows.append(dict(re.findall(r'(\w+)=([\d.]+)',line)))

assert len(rows)==7 and active and system, (len(rows),len(active),len(system))
active=union(active)
system=union(system)
runtime=sum(float(r['total_s']) for r in rows)
if 'wall_start' in rows[0] and len(sys.argv)>3:
    trace_start=datetime.fromisoformat(ET.parse(sys.argv[3]).findtext('.//start-date')).timestamp()
    windows=[(float(r['wall_start'])-trace_start,float(r['wall_start'])-trace_start+float(r['total_s'])) for r in rows]
    print('timestamp windows')
elif len(events)==len(rows):
    windows=[(t,t+d) for t,d in sorted(events)]
    print('signpost windows')
else:
    # Each benchmark starts the next inference immediately after printing the
    # previous row. Align the last completed run to its final GPU compute event.
    right=active[-1][1]
    windows=[]
    for row in reversed(rows):
        left=right-float(row['total_s'])
        windows.append((left,right))
        right=left
    windows.reverse()
    print('windows aligned to final MLX compute event; approximate')

def show(label, indices):
    chosen=[windows[i] for i in indices]
    wall=sum(b-a for a,b in chosen)
    mlx=sum(duration(active,a,b) for a,b in chosen)
    whole=sum(duration(system,a,b) for a,b in chosen)
    decode=statistics.median(float(rows[i]['decode_tok_s']) for i in indices)
    ttft=statistics.median(float(rows[i]['first_text_s']) for i in indices)
    pauses=sum(float(rows[i]['gpu_pause_s']) for i in indices)
    print(f'{label:7} wall={wall:.3f} mlx={mlx:.3f} no_mlx={wall-mlx:.3f} mlx_pct={mlx/wall*100:.2f} system_busy={whole:.3f} idle={wall-whole:.3f} busy_pct={whole/wall*100:.2f} decode={decode:.2f} ttft={ttft:.2f} app_pauses={pauses:.2f}')

print(sys.argv[2], 'window from/to', windows[0][0],windows[-1][1], 'actual activity range',active[0][0],active[-1][1])
show('all',range(7))
show('warm',range(1,7))
show('short',range(1,4))
show('long',range(4,7))
for i,row in enumerate(rows):
 print(i,row['thermal_before'],row['thermal_after'],row['output_tokens'])
