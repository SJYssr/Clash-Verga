package probe

import (
	"bytes"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"image"
	"image/color"
	_ "image/gif"
	_ "image/jpeg"
	"image/png"
	"io"
)

const (
	faviconLimit = 256 << 10
	faviconEdge  = 512
	thumbnailMax = 96
)

func readFavicon(body io.Reader) (string, error) {
	data, err := io.ReadAll(io.LimitReader(body, faviconLimit+1))
	if err != nil || len(data) > faviconLimit {
		return "", errors.New("invalid_favicon_body")
	}
	var src image.Image
	if bytes.HasPrefix(data, []byte{0, 0, 1, 0}) {
		src, err = decodeICO(data)
	} else {
		src, err = decodeRaster(data, 0, 0)
	}
	if err != nil {
		return "", err
	}
	var out bytes.Buffer
	if err := png.Encode(&out, faviconThumbnail(src)); err != nil {
		return "", err
	}
	return base64.StdEncoding.EncodeToString(out.Bytes()), nil
}

func decodeRaster(data []byte, width, height int) (image.Image, error) {
	config, format, err := image.DecodeConfig(bytes.NewReader(data))
	if err != nil || (format != "png" && format != "jpeg" && format != "gif") ||
		config.Width < 1 || config.Width > faviconEdge || config.Height < 1 || config.Height > faviconEdge ||
		(width != 0 && (config.Width != width || config.Height != height || format != "png")) {
		return nil, errors.New("invalid_favicon_image")
	}
	// GIF 只取首帧，避免按动画帧数分配内存。
	src, _, err := image.Decode(bytes.NewReader(data))
	if err != nil || src.Bounds().Empty() || src.Bounds().Dx() > faviconEdge || src.Bounds().Dy() > faviconEdge {
		return nil, errors.New("invalid_favicon_pixels")
	}
	return src, nil
}

func decodeICO(data []byte) (image.Image, error) {
	le := binary.LittleEndian
	if len(data) < 6 {
		return nil, errors.New("invalid_ico")
	}
	count := int(le.Uint16(data[4:]))
	end := 6 + count*16
	if count > 64 || end > len(data) {
		return nil, errors.New("invalid_ico_directory")
	}
	// 目录中的宽高为 0 时表示 256。只解码一帧，避免目录项重复引用同一段压缩数据。
	var frame []byte
	var width, height int
	for offset := 6; offset < end; offset += 16 {
		entry := data[offset : offset+16]
		start, size := int(le.Uint32(entry[12:])), int(le.Uint32(entry[8:]))
		if start < end || start > len(data) || size < 8 || size > len(data)-start {
			continue
		}
		pixels := data[start : start+size]
		if !bytes.HasPrefix(pixels, []byte("\x89PNG\r\n\x1a\n")) &&
			(len(pixels) < 40 || le.Uint32(pixels) != 40 || (le.Uint16(pixels[14:]) != 24 && le.Uint16(pixels[14:]) != 32)) {
			continue
		}
		w, h := int(entry[0]-1)+1, int(entry[1]-1)+1
		if w*h > width*height {
			frame, width, height = pixels, w, h
		}
	}
	if frame == nil {
		return nil, errors.New("missing_ico_image")
	}
	if frame[0] == 0x89 {
		return decodeRaster(frame, width, height)
	}
	return decodeDIB(frame, width, height)
}

// ICO 的位图由自底向上的 BGR(A) 色彩层和单色透明掩码组成，宽高来自已校验的目录项。
func decodeDIB(data []byte, width, height int) (image.Image, error) {
	le := binary.LittleEndian
	if le.Uint32(data[4:]) != uint32(width) || le.Uint32(data[8:]) != uint32(2*height) ||
		le.Uint16(data[12:]) != 1 || le.Uint32(data[16:]) != 0 || le.Uint32(data[32:]) != 0 {
		return nil, errors.New("invalid_ico_bitmap")
	}
	step := int(le.Uint16(data[14:])) / 8
	stride, maskStride := (width*step+3)/4*4, (width+31)/32*4
	pixels := data[40:]
	if len(pixels) < stride*height {
		return nil, errors.New("short_ico_bitmap")
	}
	mask := pixels[stride*height:]
	dst := image.NewNRGBA(image.Rect(0, 0, width, height))
	hasAlpha := false
	for y := range height {
		row := pixels[(height-1-y)*stride:]
		for x := range width {
			p := row[x*step:]
			var alpha byte
			if step == 4 {
				alpha = p[3]
				hasAlpha = hasAlpha || alpha != 0
			}
			dst.SetNRGBA(x, y, color.NRGBA{R: p[2], G: p[1], B: p[0], A: alpha})
		}
	}
	// 老式 32 位位图把第四字节留空，此时和 24 位位图一样依赖掩码。
	if !hasAlpha {
		if len(mask) < maskStride*height {
			return nil, errors.New("short_ico_mask")
		}
		for y := range height {
			row := mask[(height-1-y)*maskStride:]
			for x := range width {
				if row[x/8]&(0x80>>(x%8)) == 0 {
					dst.Pix[dst.PixOffset(x, y)+3] = 255
				}
			}
		}
	}
	return dst, nil
}

func faviconThumbnail(src image.Image) *image.RGBA {
	bounds := src.Bounds()
	w, h := bounds.Dx(), bounds.Dy()
	scale := max(thumbnailMax, w, h)
	width, height := max(1, w*thumbnailMax/scale), max(1, h*thumbnailMax/scale)
	dst := image.NewRGBA(image.Rect(0, 0, width, height))
	// 按预乘透明度求均值，保留细线并防止透明边缘混入底色。
	for y := range height {
		for x := range width {
			var r, g, b, a, n uint32
			for sy := y * h / height; sy < (y+1)*h/height; sy++ {
				for sx := x * w / width; sx < (x+1)*w/width; sx++ {
					rr, gg, bb, aa := src.At(bounds.Min.X+sx, bounds.Min.Y+sy).RGBA()
					r, g, b, a, n = r+rr, g+gg, b+bb, a+aa, n+1
				}
			}
			dst.SetRGBA(x, y, color.RGBA{R: uint8(r / n >> 8), G: uint8(g / n >> 8), B: uint8(b / n >> 8), A: uint8(a / n >> 8)})
		}
	}
	return dst
}
