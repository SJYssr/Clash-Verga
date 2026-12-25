package api

import (
	"bufio"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"net"
	stdhttp "net/http"
	"testing"
	"time"

	"github.com/VOD-Studio/ArkClash/core/internal/engine"
	"github.com/metacubex/chi"
	"github.com/metacubex/http"
	"github.com/metacubex/http/httptest"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

func readWSFrame(t *testing.T, reader *bufio.Reader) []byte {
	t.Helper()
	header := make([]byte, 2)
	if _, err := io.ReadFull(reader, header); err != nil {
		t.Fatalf("read ws header: %v", err)
	}
	if header[0]&0x0f != 0x1 {
		t.Fatalf("unexpected ws opcode: 0x%x", header[0]&0x0f)
	}
	length := int(header[1] & 0x7f)
	switch length {
	case 126:
		ext := make([]byte, 2)
		if _, err := io.ReadFull(reader, ext); err != nil {
			t.Fatalf("read ws len16: %v", err)
		}
		length = int(binary.BigEndian.Uint16(ext))
	case 127:
		ext := make([]byte, 8)
		if _, err := io.ReadFull(reader, ext); err != nil {
			t.Fatalf("read ws len64: %v", err)
		}
		length = int(binary.BigEndian.Uint64(ext))
	}
	payload := make([]byte, length)
	if _, err := io.ReadFull(reader, payload); err != nil {
		t.Fatalf("read ws payload: %v", err)
	}
	return payload
}

func TestAPITrafficHistoryRingAndStream(t *testing.T) {
	opts := apiLifecycleOptions(t)
	opts.Secret = "traffic-history-secret"
	opts.Profile = "traffic"
	opts.ConfigPath = apiWriteProfile(t, opts, opts.Profile, apiLifecycleProfile)
	if err := testEng.Start(opts); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		statistic.DefaultManager.ResetStatistic()
		_ = testEng.DetachTun()
		_ = testEng.SetVpnStateFromHost("stopped", "stopped", false)
		_ = testEng.Stop()
	})

	statistic.DefaultManager.ResetStatistic()
	base := time.Now().Add(-2 * time.Minute).UnixMilli()
	// 写入 35 条样本验证 30 格环形缓冲只保留最新 30 条并按时间升序返回。
	for i := int64(0); i < 35; i++ {
		statistic.DefaultManager.RecordTrafficSample(base+i*1000, i*10, i*20)
	}
	all := statistic.DefaultManager.TrafficHistory(0)
	if len(all) != 30 || all[0].Up != 50 || all[len(all)-1].Down != 680 {
		t.Fatalf("ring buffer snapshot mismatch: len=%d first=%+v last=%+v", len(all), all[0], all[len(all)-1])
	}

	router := chi.NewRouter()
	srv := New(testEng)
	srv.Mount(router)

	// 未开启转发时，/arkclash/traffic 不返回历史曲线。
	detachedRec := httptest.NewRecorder()
	router.ServeHTTP(detachedRec, httptest.NewRequest(http.MethodGet, "/arkclash/traffic", nil))
	if detachedRec.Code != http.StatusOK {
		t.Fatalf("detached /arkclash/traffic=%d %s", detachedRec.Code, detachedRec.Body.String())
	}
	var detached trafficStreamFrame
	if err := json.Unmarshal(detachedRec.Body.Bytes(), &detached); err != nil {
		t.Fatalf("decode detached frame: %v", err)
	}
	if len(detached.History) != 0 {
		t.Fatalf("detached frame leaked history: %+v", detached.History)
	}

	// 进入转发态后，仅回填本次连接 StartedAt 之后的真实样本，忽略断连前的旧样本。
	beforeStatus := testEng.Status()
	if err := testEng.AttachTun(1, engine.TunNetworkOptions{Stack: "gvisor", MTU: 1500}, engine.AttachIdentity{
		BootID:         beforeStatus.BootID,
		Profile:        beforeStatus.Profile,
		ConfigRevision: beforeStatus.ConfigRevision,
	}); err != nil {
		t.Fatal(err)
	}
	if err := testEng.SetVpnStateFromHost("started", "running", true); err != nil {
		t.Fatal(err)
	}
	startedAt := testEng.Status().StartedAt
	if startedAt <= 0 {
		t.Fatalf("expected non-zero startedAt, got %d", startedAt)
	}
	statistic.DefaultManager.ResetStatistic()
	statistic.DefaultManager.RecordTrafficSample(startedAt-2000, 999, 888)
	statistic.DefaultManager.RecordTrafficSample(startedAt+1000, 120, 240)
	statistic.DefaultManager.RecordTrafficSample(startedAt+2000, 360, 720)

	connectedRec := httptest.NewRecorder()
	router.ServeHTTP(connectedRec, httptest.NewRequest(http.MethodGet, "/arkclash/traffic", nil))
	var connected trafficStreamFrame
	if err := json.Unmarshal(connectedRec.Body.Bytes(), &connected); err != nil {
		t.Fatalf("decode connected frame: %v", err)
	}
	if len(connected.History) != 2 || connected.History[0].Up != 120 || connected.History[1].Down != 720 {
		t.Fatalf("unexpected connected history: %+v", connected.History)
	}
	if connected.Up != 360 || connected.Down != 720 {
		t.Fatalf("connected snapshot up/down=(%d,%d), want (360,720)", connected.Up, connected.Down)
	}

	// 验证真实 WebSocket 建连后首帧立即推送历史，后续节拍帧只推轻量实时速率。
	prevInterval := testSrv.trafficInterval
	testSrv.trafficInterval = 25 * time.Millisecond
	t.Cleanup(func() { testSrv.trafficInterval = prevInterval })

	conn, err := net.DialTimeout("tcp", opts.Controller, time.Second)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	if err := conn.SetDeadline(time.Now().Add(2 * time.Second)); err != nil {
		t.Fatal(err)
	}
	_, err = fmt.Fprintf(conn, "GET /arkclash/traffic HTTP/1.1\r\nHost: %s\r\nAuthorization: Bearer %s\r\nConnection: Upgrade\r\nUpgrade: websocket\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: dHJhZmZpYy1oaXN0b3J5\r\n\r\n", opts.Controller, opts.Secret)
	if err != nil {
		t.Fatal(err)
	}
	reader := bufio.NewReader(conn)
	resp, err := stdhttp.ReadResponse(reader, &stdhttp.Request{Method: stdhttp.MethodGet})
	if err != nil || resp.StatusCode != stdhttp.StatusSwitchingProtocols {
		t.Fatalf("ws upgrade failed: resp=%v err=%v", resp, err)
	}
	var first trafficStreamFrame
	if err := json.Unmarshal(readWSFrame(t, reader), &first); err != nil {
		t.Fatalf("decode first ws frame: %v", err)
	}
	if len(first.History) < 2 || first.History[0].Up != 120 || first.History[1].Down != 720 {
		t.Fatalf("first ws frame missing expected history: %+v", first.History)
	}
	var second trafficStreamFrame
	if err := json.Unmarshal(readWSFrame(t, reader), &second); err != nil {
		t.Fatalf("decode second ws frame: %v", err)
	}
	if len(second.History) != 0 {
		t.Fatalf("subsequent ws tick should omit history: %+v", second.History)
	}
}
