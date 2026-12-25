package api

import (
	"encoding/json"
	"io"
	"strings"
	"time"

	"github.com/VOD-Studio/ArkClash/core/internal/ctrl"
	"github.com/metacubex/chi/render"
	"github.com/metacubex/http"
	"github.com/metacubex/mihomo/tunnel/statistic"
)

type trafficStreamFrame struct {
	Up        int64                     `json:"up"`
	Down      int64                     `json:"down"`
	UpTotal   int64                     `json:"upTotal"`
	DownTotal int64                     `json:"downTotal"`
	History   []statistic.TrafficSample `json:"history,omitempty"`
}

const defaultTrafficInterval = time.Second

func (s *Server) trafficStreamInterval() time.Duration {
	if s.trafficInterval > 0 {
		return s.trafficInterval
	}
	return defaultTrafficInterval
}

func (s *Server) sampleTrafficFrame(includeHistory bool) trafficStreamFrame {
	up, down := statistic.DefaultManager.Now()
	upTotal, downTotal := statistic.DefaultManager.Total()
	frame := trafficStreamFrame{
		Up:        up,
		Down:      down,
		UpTotal:   upTotal,
		DownTotal: downTotal,
	}
	if includeHistory {
		status := s.eng.Status()
		if status != nil && status.Running && status.Forward == "running" {
			history := statistic.DefaultManager.TrafficHistory(status.StartedAt)
			if len(history) > 0 {
				frame.History = history
				last := history[len(history)-1]
				frame.Up = last.Up
				frame.Down = last.Down
			}
		}
	}
	return frame
}

// getTraffic 推送实时上下行速率与累计流量：WebSocket 建连后立即回填当前连接周期最近 30 秒历史，
// 随后按秒推送轻量实时帧；非升级请求返回含历史的 JSON 快照。
func (s *Server) getTraffic(w http.ResponseWriter, r *http.Request) {
	if !strings.EqualFold(r.Header.Get("Upgrade"), "websocket") || r.Header.Get("Sec-WebSocket-Key") == "" {
		render.JSON(w, r, s.sampleTrafficFrame(true))
		return
	}
	conn, rw, err := ctrl.UpgradeWebSocket(w, r)
	if err != nil {
		return
	}
	defer conn.Close()
	closed := make(chan struct{})
	go func() {
		_, _ = io.Copy(io.Discard, rw)
		close(closed)
	}()
	initial, err := json.Marshal(s.sampleTrafficFrame(true))
	if err != nil {
		return
	}
	if conn.SetWriteDeadline(time.Now().Add(5*time.Second)) != nil || ctrl.WriteTextFrame(conn, initial) != nil {
		return
	}
	ticker := time.NewTicker(s.trafficStreamInterval())
	defer ticker.Stop()
	for {
		select {
		case <-ticker.C:
			data, err := json.Marshal(s.sampleTrafficFrame(false))
			if err != nil {
				return
			}
			if conn.SetWriteDeadline(time.Now().Add(5*time.Second)) != nil || ctrl.WriteTextFrame(conn, data) != nil {
				return
			}
		case <-closed:
			return
		case <-r.Context().Done():
			return
		}
	}
}
