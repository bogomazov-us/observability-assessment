#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Render an HTML file to PDF with WeasyPrint, loading nothing the caller did not pass.

    render-pdf.py OUT.pdf IN.html [STYLE.css ...]

The HTML and the style sheets are read by this script and handed to WeasyPrint as text. One
kind of resource is taken, because its bytes are part of the listed text: an image written into
the source as a base64 data: URL of type image/png or image/jpeg, at most 5 MiB decoded and
40 megapixels, whose bytes Pillow decodes in full as that format. Every other resource the
document asks for (an image file, an SVG or any other data: type, a malformed or mismatched
image, a style sheet, a font, a file: or http: URL) is refused: WeasyPrint gets no bytes from
the file system or the network through the document. When the document asked for anything
refused, or an image failed to load, the exit is 1, with one line per
URL, so a report cannot carry a file it does not list. The PDF is written beside OUT and moved
into place only on success, with the mode a new file gets under the umask. Once the temporary
file is created, a failure while reading, rendering or publishing, a refused resource or an
exception (exit 1), leaves no PDF at OUT, an earlier one included, and no partial file, as far
as the file system lets it be removed. A failure before that, such as the temporary file not
being created in OUT's folder, leaves OUT as it was; a removal that fails is an error of its
own. Exit 2: usage, or WeasyPrint cannot be imported. Used by tools/report-pdf.sh; tests: tools/tests/test_report_pdf.sh.
"""
import base64
import binascii
import io
import os
import re
import sys
import tempfile

DATA_IMAGE = re.compile(r"data:image/(png|jpeg);base64,([A-Za-z0-9+/=\s]*)")
DATA_IMAGE_MAX = 5 * 1024 * 1024   # bytes, decoded
DATA_IMAGE_PIXELS = 40_000_000
FORMATS = {"png": "PNG", "jpeg": "JPEG"}


def data_image(url):
    """(resource, None) for a PNG or JPEG written into the source as a base64 data: URL that
    decodes in full as its declared format; (None, reason) for any other data: URL; (None, None)
    for a URL that is not data:."""
    if not url.startswith("data:"):
        return None, None
    m = DATA_IMAGE.fullmatch(url)
    if not m:
        return None, "only base64 data: images of type image/png or image/jpeg are taken"
    try:
        body = base64.b64decode(re.sub(r"\s", "", m.group(2)), validate=True)
    except (binascii.Error, ValueError):
        return None, "the base64 does not decode"
    if len(body) > DATA_IMAGE_MAX:
        return None, f"{len(body)} bytes, over the {DATA_IMAGE_MAX} byte limit"
    try:
        from PIL import Image
        with Image.open(io.BytesIO(body)) as im:
            if im.format != FORMATS[m.group(1)]:
                return None, f"declared image/{m.group(1)}, the bytes are {im.format or 'not an image'}"
            if im.width * im.height > DATA_IMAGE_PIXELS:
                return None, f"{im.width}x{im.height} pixels, over the {DATA_IMAGE_PIXELS} pixel limit"
            im.load()
    except Exception as e:  # not an image, truncated, or a decoder limit
        return None, f"the bytes do not decode as image/{m.group(1)}: {type(e).__name__}"
    return {"string": body, "mime_type": f"image/{m.group(1)}"}, None


def main(argv):
    if len(argv) < 2:
        print(__doc__.strip().splitlines()[2].strip(), file=sys.stderr)
        return 2
    out, src, styles = argv[0], argv[1], argv[2:]
    try:
        import weasyprint
    except ImportError as e:
        print(f"render-pdf.py: cannot import weasyprint: {e}", file=sys.stderr)
        return 2
    import logging
    asked = []
    failed = []

    class Failed(logging.Handler):
        # an image WeasyPrint could not load is left out of the PDF with a log line: a failure here
        def emit(self, record):
            msg = record.getMessage()
            if msg.startswith("Failed to load"):
                failed.append(msg[:200])

    log = logging.getLogger("weasyprint")
    log.setLevel(logging.ERROR)
    log.propagate = False
    log.addHandler(Failed())

    def refuse(url, *args, **kwargs):
        image, why = data_image(url)
        if image is not None:
            return image
        asked.append(f"{url[:60]}... ({why})" if why else url)
        raise ValueError(f"render-pdf.py loads no resource: {url}")

    def text(path):
        with open(path, encoding="utf-8") as f:
            return f.read()

    # The PDF is written to a temporary file beside OUT and moved into place only when the
    # rendering completed and asked for nothing: a failed render leaves no partial OUT.
    # Once mkstemp has succeeded, any failure, a refused resource or an exception, leaves no PDF
    # at OUT: an earlier one is removed, so an old report is never taken for the one that
    # failed. A failure in mkstemp itself leaves OUT as it was. The PDF gets the mode a new file
    # gets under the umask, not mkstemp's 0600.
    fd, part = tempfile.mkstemp(prefix=".render-", suffix=".pdf", dir=os.path.dirname(os.path.abspath(out)))
    os.close(fd)
    umask = os.umask(0)
    os.umask(umask)
    done = False
    try:
        css = [weasyprint.CSS(string=text(s), url_fetcher=refuse) for s in styles]
        # base_url is a name only: relative URLs resolve against it, and then reach refuse().
        html = weasyprint.HTML(string=text(src), base_url=os.path.abspath(src), url_fetcher=refuse)
        html.write_pdf(part, stylesheets=css)
        if not asked and not failed:
            os.chmod(part, 0o666 & ~umask)
            os.replace(part, out)
            done = True
    except Exception as e:
        print(f"render-pdf.py: the render failed, no PDF is left: {type(e).__name__}: {e}", file=sys.stderr)
        return 1
    finally:
        if os.path.exists(part):
            os.remove(part)
        if not done and os.path.exists(out):
            os.remove(out)
    if asked or failed:
        for url in dict.fromkeys(asked):
            print(f"render-pdf.py: the document asks for a resource, and none is loaded: {url[:200]}",
                  file=sys.stderr)
        for msg in dict.fromkeys(failed):
            if "loads no resource" not in msg:  # a refusal is reported above
                print(f"render-pdf.py: an image did not load: {msg}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
