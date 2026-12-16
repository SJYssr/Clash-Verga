package probe

import (
	"bytes"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"image"
	"image/gif"
	"image/jpeg"
	"image/png"
	"io"
	"testing"

	"github.com/metacubex/http"
)

func TestFaviconRequest(t *testing.T) {
	parse := func(req RequestBody) (RequestBody, error) {
		t.Helper()
		body, err := json.Marshal(req)
		if err != nil {
			t.Fatal(err)
		}
		got, _, err := readProbeRequest(&http.Request{Body: io.NopCloser(bytes.NewReader(body))})
		return got, err
	}
	base := RequestBody{URL: "https://example.org/favicon.ico", Method: "GET", BodyMode: "favicon", Timeout: 2000}
	if got, err := parse(base); err != nil || !got.NoRedirect {
		t.Fatalf("redirect blocked=%t err=%v", got.NoRedirect, err)
	}
	for name, change := range map[string]func(*RequestBody){
		"credentials":   func(r *RequestBody) { r.URL = "https://user@example.org/" },
		"authorization": func(r *RequestBody) { r.Headers = map[string]string{"AUTHorization": "test"} },
		"post":          func(r *RequestBody) { r.Method = "POST" },
		"head":          func(r *RequestBody) { r.Method = "HEAD" },
		"body":          func(r *RequestBody) { r.Body = "test" },
		"scan":          func(r *RequestBody) { r.ScanPattern = "test" },
	} {
		bad := base
		change(&bad)
		if _, err := parse(bad); err == nil {
			t.Errorf("accepted %s", name)
		}
	}
}

func faviconImage(t *testing.T, data []byte) image.Image {
	t.Helper()
	body, err := ReadBody(bytes.NewReader(data), "favicon", nil)
	if err != nil {
		t.Fatal(err)
	}
	raw, err := base64.StdEncoding.DecodeString(body)
	if err != nil {
		t.Fatal(err)
	}
	img, err := png.Decode(bytes.NewReader(raw))
	if err != nil {
		t.Fatal(err)
	}
	return img
}

func icoFrame(width, height byte, data []byte) []byte {
	header := []byte{0, 0, 1, 0, 1, 0, width, height, 0, 0, 1, 0, 0, 0}
	header = binary.LittleEndian.AppendUint32(header, uint32(len(data)))
	header = binary.LittleEndian.AppendUint32(header, 22)
	return append(header, data...)
}

func TestFaviconFormats(t *testing.T) {
	src := image.NewRGBA(image.Rect(0, 0, 256, 128))
	var p, j, g bytes.Buffer
	if err := png.Encode(&p, src); err != nil {
		t.Fatal(err)
	}
	if err := jpeg.Encode(&j, src, nil); err != nil {
		t.Fatal(err)
	}
	if err := gif.Encode(&g, src, nil); err != nil {
		t.Fatal(err)
	}
	for name, data := range map[string][]byte{
		"png": p.Bytes(), "jpeg": j.Bytes(), "gif": g.Bytes(), "ico": icoFrame(0, 128, p.Bytes()),
	} {
		t.Run(name, func(t *testing.T) {
			if got := faviconImage(t, data).Bounds(); got != image.Rect(0, 0, 96, 48) {
				t.Fatalf("thumbnail bounds=%v", got)
			}
		})
	}
}

func TestFaviconDIB(t *testing.T) {
	for _, bits := range []byte{24, 32} {
		// 每行两个像素，24 位时末尾两个字节为填充。第一行位于图像底部。
		dib := make([]byte, 40+16+8)
		dib[0], dib[4], dib[8], dib[12], dib[14] = 40, 2, 4, 1, bits
		dib[40], dib[50], dib[60] = 255, 255, 0x40
		img := faviconImage(t, icoFrame(2, 2, dib))
		r, _, _, a := img.At(0, 0).RGBA()
		_, _, b, _ := img.At(0, 1).RGBA()
		_, _, _, masked := img.At(1, 0).RGBA()
		if r != 65535 || b != 65535 || a != 65535 || masked != 0 {
			t.Errorf("%d-bit: red=%d blue=%d alpha=%d masked=%d", bits, r, b, a, masked)
		}
		if bits == 32 {
			dib[51] = 128
			img = faviconImage(t, icoFrame(2, 2, dib[:56]))
			if _, _, _, alpha := img.At(0, 0).RGBA(); alpha != 128*257 {
				t.Errorf("alpha=%d", alpha)
			}
		}
	}
}

func TestFaviconRejectsInvalidData(t *testing.T) {
	var wide, small bytes.Buffer
	if err := png.Encode(&wide, image.NewRGBA(image.Rect(0, 0, faviconEdge+1, 1))); err != nil {
		t.Fatal(err)
	}
	if err := png.Encode(&small, image.NewRGBA(image.Rect(0, 0, 1, 1))); err != nil {
		t.Fatal(err)
	}
	dib := make([]byte, 40)
	dib[0], dib[4], dib[8], dib[12], dib[14] = 40, 2, 4, 1, 32
	invalidOffset := icoFrame(2, 2, dib)
	binary.LittleEndian.PutUint32(invalidOffset[18:], 0xffffffff)
	for name, data := range map[string][]byte{
		"html":          []byte("<html>"),
		"wide":          wide.Bytes(),
		"oversize":      append(small.Bytes(), make([]byte, faviconLimit)...),
		"directory":     {0, 0, 1, 0, 255, 255},
		"offset":        invalidOffset,
		"truncated":     icoFrame(2, 2, dib),
		"no mask":       icoFrame(2, 2, append(dib, make([]byte, 16)...)),
		"size mismatch": icoFrame(3, 2, append(dib, make([]byte, 24)...)),
	} {
		if body, err := ReadBody(bytes.NewReader(data), "favicon", nil); err == nil || body != "" {
			t.Errorf("accepted %s", name)
		}
	}
}
