"""The resume as a PDF, written byte by byte with no library: Helvetica and Helvetica-Bold (the PDF base fonts, nothing embedded),
US Letter, lines wrapped by the fonts' own character widths. Nothing in it changes between builds (no dates, no ids), so the
committed file is exactly what the build writes."""
import re

# Helvetica and Helvetica-Bold widths of the printable ASCII characters (32 to 126), in thousandths of the font size
_W = {"F1": [278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278, 556, 556, 556, 556, 556, 556, 556, 556,
             556, 556, 278, 278, 584, 584, 584, 556, 1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778,
             667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556, 333, 556, 556, 500, 556, 556, 278, 556,
             556, 222, 222, 500, 222, 833, 556, 556, 556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584],
      "F2": [278, 333, 474, 556, 556, 889, 722, 238, 333, 333, 389, 584, 278, 333, 278, 278, 556, 556, 556, 556, 556, 556, 556, 556,
             556, 556, 333, 333, 584, 584, 584, 611, 975, 722, 722, 722, 722, 667, 611, 778, 722, 278, 556, 722, 611, 833, 722, 778,
             667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 333, 278, 333, 584, 556, 333, 556, 611, 556, 611, 556, 333, 611,
             611, 278, 278, 556, 278, 889, 611, 611, 611, 611, 389, 556, 333, 611, 556, 778, 556, 556, 500, 389, 280, 389, 584]}
PAGE_W, PAGE_H, MARGIN = 612, 792, 54


# the characters past ASCII the resume uses, by their Adobe Helvetica / Helvetica-Bold widths (the same in both)
_WIDE = {"·": 278, "–": 556, "—": 1000, "•": 350, "…": 1000}


def known_width(c):
    return 32 <= ord(c) <= 126 or c in _WIDE


def _width(text, font, size):
    w = _W[font]
    return sum(w[ord(c) - 32] if 32 <= ord(c) <= 126 else _WIDE.get(c, 556) for c in text) * size / 1000


def _wrap(text, font, size, width, rest=None):
    """Lines of at most width; after the first, at most rest (a hanging indent's narrower width)."""
    lines, cur = [], ""
    for word in text.split(" "):
        trial = f"{cur} {word}" if cur else word
        if cur and _width(trial, font, size) > (width if not lines else (rest or width)):
            lines.append(cur)
            cur = word
        else:
            cur = trial
    return lines + [cur]


def _pdf_string(text):
    raw = text.encode("cp1252", errors="replace")
    return b"(" + raw.replace(b"\\", b"\\\\").replace(b"(", b"\\(").replace(b")", b"\\)") + b")"


LINK = re.compile(r"(?:https://|(?:github|linkedin)\.com/)[^\s()]+")


def build(blocks):
    """blocks: (font 'F1' regular or 'F2' bold, size, text, indent, space before). A text starting with a bullet hangs its
    wrapped lines under its words; every web address is a clickable link. Returns the PDF's bytes."""
    pages, ops, links, y = [], [], [], PAGE_H - MARGIN
    for font, size, text, indent, before in blocks:
        lead = size * 1.3
        width = PAGE_W - 2 * MARGIN - indent
        hang = _width("•  ", font, size) if text.startswith("•  ") else 0
        lines = _wrap(text, font, size, width, width - hang)
        y -= before
        keep = 3 * lead if font == "F2" else 0  # a heading keeps room for the start of what follows it
        if y - lead * len(lines) - keep < MARGIN and ops:
            pages.append((ops, links))
            ops, links, y = [], [], PAGE_H - MARGIN
        for i, line in enumerate(lines):
            y -= lead
            x = MARGIN + indent + (hang if i else 0)
            ops.append(b"BT /" + font.encode() + b" " + str(size).encode() + b" Tf " + f"{x:.1f} {y:.1f}".encode()
                       + b" Td " + _pdf_string(line) + b" Tj ET")
            for m in LINK.finditer(line):
                url = m.group(0).rstrip(".,;:")
                x0 = x + _width(line[:m.start()], font, size)
                links.append((url if url.startswith("https://") else "https://" + url,
                              x0, y - 2, x0 + _width(url, font, size), y + size))
    pages.append((ops, links))
    objs = [b"<< /Type /Catalog /Pages 2 0 R >>", None,
            b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
            b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>"]
    kids = []
    for ops, links in pages:
        stream = b"\n".join(ops)
        objs.append(b"<< /Length " + str(len(stream)).encode() + b" >>\nstream\n" + stream + b"\nendstream")
        contents, annots = len(objs), []
        for url, x0, y0, x1, y1 in links:
            objs.append(f"<< /Type /Annot /Subtype /Link /Rect [{x0:.1f} {y0:.1f} {x1:.1f} {y1:.1f}] /Border [0 0 0] "
                        f"/A << /S /URI /URI ".encode() + _pdf_string(url) + b" >> >>")
            annots.append(len(objs))
        objs.append(f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {PAGE_W} {PAGE_H}] /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> "
                    f"/Contents {contents} 0 R /Annots [{' '.join(f'{a} 0 R' for a in annots)}] >>".encode())
        kids.append(len(objs))
    objs[1] = f"<< /Type /Pages /Kids [{' '.join(f'{k} 0 R' for k in kids)}] /Count {len(kids)} >>".encode()
    out, offsets = bytearray(b"%PDF-1.4\n"), []
    for i, body in enumerate(objs, 1):
        offsets.append(len(out))
        out += f"{i} 0 obj\n".encode() + body + b"\nendobj\n"
    xref = len(out)
    out += f"xref\n0 {len(objs) + 1}\n0000000000 65535 f \n".encode() + b"".join(f"{o:010d} 00000 n \n".encode() for o in offsets)
    out += f"trailer\n<< /Size {len(objs) + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode()
    return bytes(out)
