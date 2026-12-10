#!/usr/bin/env python3
"""Checks the resume's downloadable files as the build writes them (site/resume.xml, .json, .txt, .pdf):
  - every character in the PDF's text has a known Helvetica width (an unknown one throws off wrapping,
    bullet indents and link boxes), equal to the installed font's where /System/Library/Fonts/Helvetica.ttc exists;
  - the page, XML, JSON, text and PDF hold the same roles in the same order, word for word, with the same addresses
    (self-tests prove a swapped role, a changed point and a name found only inside another word are caught);
  - the PDF is two builds the same, has its pages, and every link box points to an https address with no
    trailing punctuation;
  - the JSON parses and every work date is a four-digit year or "present";
  - the XML parses with root <resume>, and the text starts with the name.
Exit 0 when all hold, 1 otherwise.

  python3 tools/resume_files_check.py
"""
import json
import os
import re
import struct
import sys
import xml.etree.ElementTree as ET

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "docs", "pages"))
import resume_page  # noqa: E402
import resume_pdf  # noqa: E402

problems = []

# every character the PDF draws has its own width
unknown = sorted({c for _, _, text, _, _ in resume_page.pdf_blocks() for c in text if not resume_pdf.known_width(c)})
if unknown:
    problems.append("PDF characters with no Helvetica width: " + " ".join(f"{c!r} U+{ord(c):04X}" for c in unknown))

# every width the PDF uses, against Helvetica's own metrics where the font is installed (macOS); elsewhere said, not failed
HELVETICA = "/System/Library/Fonts/Helvetica.ttc"


def font_widths(data, offset):
    """{character: advance width in thousandths of the em} of one font in a TrueType collection, read from its own
    head, hhea, hmtx and cmap (format 4) tables, and its PostScript name."""
    n = struct.unpack(">H", data[offset + 4:offset + 6])[0]
    tables = {data[offset + 12 + 16 * i:offset + 16 + 16 * i].decode("latin-1"):
              struct.unpack(">II", data[offset + 20 + 16 * i:offset + 28 + 16 * i]) for i in range(n)}
    head, hhea, hmtx, cmap, name = (tables[t][0] for t in ("head", "hhea", "hmtx", "cmap", "name"))
    upem = struct.unpack(">H", data[head + 18:head + 20])[0]
    metrics = struct.unpack(">H", data[hhea + 34:hhea + 36])[0]
    advance = [struct.unpack(">H", data[hmtx + 4 * i:hmtx + 4 * i + 2])[0] for i in range(metrics)]
    glyph = {}
    for i in range(struct.unpack(">H", data[cmap + 2:cmap + 4])[0]):
        platform, encoding, sub = struct.unpack(">HHI", data[cmap + 4 + 8 * i:cmap + 12 + 8 * i])
        s = cmap + sub
        if (platform == 0 or (platform == 3 and encoding == 1)) and struct.unpack(">H", data[s:s + 2])[0] == 4:
            segs = struct.unpack(">H", data[s + 6:s + 8])[0] // 2
            ends = struct.unpack(f">{segs}H", data[s + 14:s + 14 + 2 * segs])
            starts = struct.unpack(f">{segs}H", data[s + 16 + 2 * segs:s + 16 + 4 * segs])
            deltas = struct.unpack(f">{segs}h", data[s + 16 + 4 * segs:s + 16 + 6 * segs])
            ro = s + 16 + 6 * segs
            ranges = struct.unpack(f">{segs}H", data[ro:ro + 2 * segs])
            for k in range(segs):
                for c in range(starts[k], min(ends[k], 0x2100) + 1):
                    if ranges[k] == 0:
                        g = (c + deltas[k]) & 0xFFFF
                    else:
                        at = ro + 2 * k + ranges[k] + 2 * (c - starts[k])
                        g = struct.unpack(">H", data[at:at + 2])[0]
                        g = (g + deltas[k]) & 0xFFFF if g else 0
                    if g:
                        glyph[chr(c)] = g
            break
    count, strings = struct.unpack(">HH", data[name + 2:name + 6])
    ps = ""
    for i in range(count):
        platform, _, _, nid, length, at = struct.unpack(">HHHHHH", data[name + 6 + 12 * i:name + 18 + 12 * i])
        if nid == 6:
            raw = data[name + strings + at:name + strings + at + length]
            ps = raw.decode("utf-16-be") if platform == 3 else raw.decode("latin-1")
            break
    return ps, {c: round(advance[min(g, metrics - 1)] * 1000 / upem) for c, g in glyph.items()}


used = {font: {c for f, _, text, _, _ in resume_page.pdf_blocks() if f == font for c in text} for font in ("F1", "F2")}
if os.path.exists(HELVETICA):
    with open(HELVETICA, "rb") as fh:
        ttc = fh.read()
    fonts = dict(font_widths(ttc, o) for o in struct.unpack(f">{struct.unpack('>I', ttc[8:12])[0]}I", ttc[12:12 + 4 * struct.unpack('>I', ttc[8:12])[0]]))
    for f, ps in (("F1", "Helvetica"), ("F2", "Helvetica-Bold")):
        for c in sorted(used[f] | {"•", "·", "–"}):
            ours = round(resume_pdf._width(c, f, 1000))
            if ps not in fonts:
                problems.append(f"{ps} is not in {HELVETICA}, which holds " + ", ".join(f"{k} ({len(v)} characters)" for k, v in fonts.items()))
                break
            if c not in fonts[ps]:
                problems.append(f"{ps}: {c!r} not in the installed font ({len(fonts[ps])} characters read)")
            elif abs(fonts[ps][c] - ours) > 1:
                problems.append(f"{ps}: {c!r} U+{ord(c):04X} measured {ours}, the font says {fonts[ps][c]}")
    if "Helvetica" in fonts and abs(fonts["Helvetica"].get("•", 556) - 556) <= 1:
        problems.append("the width check would not have caught the old guess of 556 for the bullet")
    print(f"widths: every character the PDF uses checked against {HELVETICA}; the old 556 bullet guess would fail "
          f"(the font says {fonts.get('Helvetica', {}).get('•')})")
else:
    print(f"widths: not compared ({HELVETICA} is not on this machine); every character still has a width")

# the PDF: the same on every build, with pages and clean links
pdf = resume_page.resume_pdf()
if pdf != resume_page.resume_pdf():
    problems.append("the PDF differs between two builds")
if not pdf.startswith(b"%PDF-1.4") or b"/Type /Page " not in pdf:
    problems.append("the PDF has no header or no pages")
for url in re.findall(rb"/URI \(([^)]*)\)", pdf):
    if not url.startswith(b"https://") or url[-1:] in b".,;:":
        problems.append(f"bad PDF link {url!r}")

# the JSON: dates are years or present
data = json.loads(resume_page.resume_json())
for w in data["work"]:
    for key in ("startDate", "endDate"):
        if key in w and not re.fullmatch(r"\d{4}|present", w[key]):
            problems.append(f"{w['name']}: {key} {w[key]!r}")

# the XML and the text
if ET.fromstring(resume_page.resume_xml()).tag != "resume":
    problems.append("resume.xml's root is not <resume>")
if not resume_page.resume_text().startswith("CONSTANTIN ALEXANDER"):
    problems.append("resume.txt does not start with the name")

# the formats agree: the XML and JSON hold the record's roles in order (company, title and dates); the page, XML, text
# and PDF each hold every company and title in the record's order, every approach and point word for word, every address
roles = [(c, t) for _, rs in resume_page.ERAS for c, t, _, _ in rs]
pdf_text = "\n".join(text for _, _, text, _, _ in resume_page.pdf_blocks())
formats = {"page": resume_page.body, "xml": resume_page.resume_xml(), "text": resume_page.resume_text(), "pdf": pdf_text}
xml_roles = [(r.get("company"), r.get("title")) for r in ET.fromstring(resume_page.resume_xml()).iter("role")]
json_roles = [(w["name"], " · ".join([w["position"]] + ([("current" if w.get("endDate") == "present" else
               w["startDate"] if w["startDate"] == w["endDate"] else f"{w['startDate']}–{w['endDate']}")]
               if w.get("endDate") else [])) if w["position"] else "") for w in data["work"]]
for name, got in (("xml", xml_roles), ("json", json_roles)):
    if got != roles:
        problems.append(f"{name} roles differ from the record: " + "; ".join(f"{a} != {b}" for a, b in zip(got, roles) if a != b)
                        + ("" if len(got) == len(roles) else f" ({len(got)} roles, the record has {len(roles)})"))
points = [p for _, rs in resume_page.ERAS for _, _, a, ps in rs for p in ([a] if a else []) + ps]


def agrees(name, text):
    """What in one format's text differs from the record: a company or title missing or out of the record's order,
    an approach or point not word for word, an address missing."""
    found = []
    plain = text.replace("&amp;", "&").replace("&#x27;", "'").replace("&#39;", "'").replace("&quot;", '"')
    at = 0
    for company, title in roles:
        for part in (company, title):
            if not part:
                continue
            word = re.compile(r"(?<![\w-])" + re.escape(part) + r"(?![\w-])")  # whole words: "GE" never inside "MANAGER"
            m = word.search(plain, at)
            if not m:
                found.append(f"{name}: {part!r} missing or out of order" if word.search(plain) else f"{name}: missing {part!r}")
            else:
                at = m.start()
    flat = " ".join(plain.split())
    found += [f"{name}: a point differs from the record: {p[:60]!r}" for p in points if " ".join(p.split()) not in flat]
    found += [f"{name}: missing the address {a}" for a in (resume_page.LI, resume_page.GH, resume_page.SITE) if a not in plain]
    return found


for name, text in formats.items():
    problems += agrees(name, text)

# the check itself: a text with two roles swapped and a point changed must be caught on both counts
text = resume_page.resume_text()
first, second = roles[0][0], roles[1][0]  # the two newest companies, swapped
swapped = text.replace(first, "\0").replace(second, first).replace("\0", second).replace(points[1], points[1].replace(" ", " changed ", 1))
caught = agrees("self-test", swapped)
if not any("out of order" in c for c in caught) or not any("point differs" in c for c in caught):
    problems.append("the check did not catch a swapped role and a changed point: " + "; ".join(caught[:3]))
# and a short name found only inside other words ("GE" in "MANAGEMENT") counts as missing
lone = re.sub(r"(?<![\w-])GE(?![\w-])", "General Electric", text) + "\nCHANGE"  # "GE" left only inside a word
if not any("'GE'" in c for c in agrees("self-test", lone)):
    problems.append("the check found 'GE' inside other words after the GE role was renamed")

for p in problems:
    print("FAIL ", p)
print(f"== resume files: {len(problems)} problem(s)")
sys.exit(1 if problems else 0)
