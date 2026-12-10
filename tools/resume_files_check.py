#!/usr/bin/env python3
"""Checks the resume's downloadable files as the build writes them (site/resume.xml, .json, .txt, .pdf):
  - every character in the PDF's text has a known Helvetica width (an unknown one throws off wrapping,
    bullet indents and link boxes);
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
            i = plain.find(part, at) if part else at
            if i < 0:
                found.append(f"{name}: {part!r} missing or out of order" if part in plain else f"{name}: missing {part!r}")
            else:
                at = i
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

for p in problems:
    print("FAIL ", p)
print(f"== resume files: {len(problems)} problem(s)")
sys.exit(1 if problems else 0)
