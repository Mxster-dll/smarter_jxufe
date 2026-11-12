"""Extract the official 2014 standard DOCX into native-reader blocks.

Usage: python tool/tice/extract_standard_original.py INPUT.docx OUTPUT.json
Requires python-docx. Distances stored as OMML math and merged Word table cells
must be preserved. The downloaded Office source itself is not bundled.
"""
import hashlib
import json
import sys
from pathlib import Path
from docx import Document
from docx.oxml.ns import qn


def text(element):
    parts = []
    for node in element.iter():
        if node.tag in (qn('w:t'), '{http://schemas.openxmlformats.org/officeDocument/2006/math}t'):
            parts.append(node.text or '')
        elif node.tag == qn('w:br'):
            parts.append('\n')
    return ''.join(parts).strip()


def extract_table(table):
    columns = len(table.tblGrid.gridCol_lst)
    rows, spans, active = [], {}, {}
    for r, tr in enumerate(table.tr_lst):
        row = [''] * columns
        before = tr.trPr.find(qn('w:gridBefore')) if tr.trPr is not None else None
        c = int(before.get(qn('w:val'))) if before is not None else 0
        next_active = {}
        for tc in tr.tc_lst:
            props = tc.tcPr
            span = props.find(qn('w:gridSpan')) if props is not None else None
            width = int(span.get(qn('w:val'))) if span is not None else 1
            merge = props.find(qn('w:vMerge')) if props is not None else None
            continuation = merge is not None and merge.get(qn('w:val')) != 'restart'
            if continuation:
                anchor = active[c]
                key = str(anchor[0] * columns + anchor[1])
                spans[key][0] += 1
            else:
                anchor = (r, c)
                row[c] = '\n'.join(text(p) for p in tc.p_lst).strip()
                if width > 1 or merge is not None:
                    spans[str(r * columns + c)] = [1, width]
            if merge is not None:
                for x in range(c, c + width):
                    next_active[x] = anchor
            c += width
        after = tr.trPr.find(qn('w:gridAfter')) if tr.trPr is not None else None
        after_count = int(after.get(qn('w:val'))) if after is not None else 0
        if c + after_count != columns:
            raise ValueError(f'row {r} spans {c + after_count} columns, expected {columns}')
        rows.append(row)
        active = next_active
    return {'type': 'table', 'rows': rows, 'spans': spans}


def main():
    source, destination = map(Path, sys.argv[1:3])
    document = Document(source)
    blocks = []
    for child in document.element.body.iterchildren():
        if child.tag == qn('w:p'):
            value = text(child)
            if value and value not in ('附件：', '国家学生体质健康标准（2014年修订）'):
                blocks.append({'type': 'paragraph', 'text': value})
        elif child.tag == qn('w:tbl'):
            blocks.append(extract_table(child))
    payload = {
        'title': '国家学生体质健康标准（2014年修订）',
        'source': 'https://www.csh.moe.edu.cn/wtzx/zcwj/20141226/2c909e854a8490a4014a84fda9b4001d.html',
        'sha256': hashlib.sha256(source.read_bytes()).hexdigest(),
        'blocks': blocks,
    }
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print(f"Extracted {len(blocks)} blocks, {sum(b['type'] == 'table' for b in blocks)} tables")


if __name__ == '__main__':
    main()
