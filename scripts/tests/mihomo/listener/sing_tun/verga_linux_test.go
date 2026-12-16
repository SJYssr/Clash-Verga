//go:build linux && with_gvisor

package sing_tun_test

import (
	"bytes"
	"crypto/rand"
	"fmt"
	"io"
	"net"
	"net/netip"
	"os"
	"testing"
	"time"

	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/adapter/outbound"
	C "github.com/metacubex/mihomo/constant"
	LC "github.com/metacubex/mihomo/listener/config"
	"github.com/metacubex/mihomo/listener/sing_tun"
	R "github.com/metacubex/mihomo/rules/common"
	"github.com/metacubex/mihomo/transport/socks5"
	"github.com/metacubex/mihomo/tunnel"
	"golang.org/x/sys/unix"
)

// 仅在单独的网络命名空间中运行。测试端点只处理固定目的地址，不连接外网。
const echoDestination = "192.0.2.42:7621"

func serveEcho(conn net.Conn, packets net.PacketConn, data []byte) error {
	defer conn.Close()
	deadline := time.Now().Add(8 * time.Second)
	_ = conn.SetDeadline(deadline)
	addr, cmd, _, err := socks5.ServerHandshake(conn, nil)
	if err != nil {
		return err
	}
	switch cmd {
	case socks5.CmdConnect:
		if addr.String() != echoDestination {
			return fmt.Errorf("TCP target %s", addr)
		}
		buf := make([]byte, len(data))
		if _, err := io.ReadFull(conn, buf); err != nil {
			return err
		}
		if !bytes.Equal(data, buf) {
			return fmt.Errorf("TCP outbound mismatch")
		}
		_, err = conn.Write(buf)
		return err
	case socks5.CmdUDPAssociate:
		_ = packets.SetDeadline(deadline)
		buf := make([]byte, 2048)
		n, peer, err := packets.ReadFrom(buf)
		if err != nil {
			return err
		}
		target, payload, err := socks5.DecodeUDPPacket(buf[:n])
		if err != nil {
			return err
		}
		if target.String() != echoDestination || !bytes.Equal(data, payload) {
			return fmt.Errorf("UDP target or payload mismatch")
		}
		if _, err = packets.WriteTo(buf[:n], peer); err != nil {
			return err
		}
		// 等待调用方主动关闭关联，避免回包到达之前关闭控制连接。
		_, err = io.Copy(io.Discard, conn)
		return err
	default:
		return fmt.Errorf("unexpected SOCKS request %d", cmd)
	}
}

func TestVergaIsolatedTun(t *testing.T) {
	if os.Getenv("VERGA_ISOLATED_TUN") != "1" {
		t.Skip("requires a private namespace with preconfigured vgtest")
	}
	if os.Geteuid() == 0 {
		t.Fatal("test must run unprivileged")
	}
	ifaces, err := net.Interfaces()
	if err != nil {
		t.Fatal(err)
	}
	for _, dev := range ifaces {
		if dev.Name != "lo" && dev.Name != "vgtest" {
			t.Fatalf("unexpected network interface in test namespace")
		}
	}
	fd, err := unix.Open("/dev/net/tun", unix.O_RDWR|unix.O_CLOEXEC, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer unix.Close(fd)
	ifr, err := unix.NewIfreq("vgtest")
	if err != nil {
		t.Fatal(err)
	}
	ifr.SetUint16(unix.IFF_TUN | unix.IFF_NO_PI)
	if err = unix.IoctlIfreq(fd, unix.TUNSETIFF, ifr); err != nil {
		t.Fatal(err)
	}
	control, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer control.Close()
	packets, err := net.ListenPacket("udp4", control.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer packets.Close()
	proxy, err := outbound.NewSocks5(outbound.Socks5Option{
		Name: "LOCAL-ECHO", Server: "127.0.0.1", Port: control.Addr().(*net.TCPAddr).Port, UDP: true})
	if err != nil {
		t.Fatal(err)
	}
	match, err := R.NewIPCIDR("192.0.2.42/32", "LOCAL-ECHO")
	if err != nil {
		t.Fatal(err)
	}
	tunnel.UpdateProxies(map[string]C.Proxy{"LOCAL-ECHO": adapter.NewProxy(proxy), "REJECT": adapter.NewProxy(outbound.NewReject())}, nil)
	tunnel.UpdateRules([]C.Rule{match, R.NewMatch("REJECT")}, nil, nil)
	tunnel.SetMode(tunnel.Rule)
	tunnel.OnRunning()
	tunnel.ArkClashResumeForwarding()
	defer tunnel.OnSuspend()
	defer tunnel.ArkClashSuspendForwarding()
	stack := C.TunGvisor
	if name := os.Getenv("VERGA_STACK"); name != "" {
		var ok bool
		stack, ok = C.StackTypeMapping[name]
		if !ok {
			t.Fatalf("unknown stack %s", name)
		}
	}
	listener, err := sing_tun.New(LC.Tun{Enable: true, Device: "vgtest", Stack: stack, MTU: 1500,
		DNSHijack: []string{"172.19.0.2:53"}, Inet4Address: []netip.Prefix{netip.MustParsePrefix("172.19.0.1/30")},
		AutoRoute: false, AutoDetectInterface: false, FileDescriptor: fd}, tunnel.Tunnel)
	if err != nil {
		t.Fatal(err)
	}
	defer func() {
		if err := listener.Close(); err != nil {
			t.Error(err)
		}
		if _, err := unix.FcntlInt(uintptr(fd), unix.F_GETFD, 0); err != nil {
			t.Errorf("platform FD no longer usable: %v", err)
		}
	}()
	for _, network := range []string{"tcp4", "udp4"} {
		n := 65536
		if network == "udp4" {
			n = 1137
		}
		payload := make([]byte, n)
		if _, err = rand.Read(payload); err != nil {
			t.Fatal(err)
		}
		done := make(chan error, 1)
		go func() {
			c, err := control.Accept()
			if err != nil {
				done <- err
				return
			}
			done <- serveEcho(c, packets, payload)
		}()
		client, err := net.DialTimeout(network, echoDestination, 5*time.Second)
		if err != nil {
			t.Fatal(err)
		}
		_ = client.SetDeadline(time.Now().Add(7 * time.Second))
		if _, err = client.Write(payload); err != nil {
			_ = client.Close()
			t.Fatal(err)
		}
		buf := make([]byte, n)
		_, err = io.ReadFull(client, buf)
		_ = client.Close()
		if err != nil || !bytes.Equal(payload, buf) {
			select {
			case report := <-done:
				t.Logf("endpoint: %v", report)
			default:
			}
			t.Fatalf("%s relay failed: %v", network, err)
		}
		if network == "udp4" {
			if err = tunnel.ArkClashSuspendForwarding(); err != nil {
				t.Fatal(err)
			}
		}
		select {
		case err := <-done:
			if err != nil {
				t.Fatal(err)
			}
		case <-time.After(4 * time.Second):
			t.Fatal("control connection still open")
		}
		t.Logf("verified %s %s via file descriptor, %s, IP-CIDR and SOCKS5, %d bytes each direction", network, echoDestination, stack, n)
	}
}
