// 资源按语义键延迟解析，首屏不创建整套图标的 Resource 对象。
export function vergaIcon(name: string): Resource | undefined {
  switch (name) {
    case 'dashboard': return $r('app.media.verga_house');
    case 'proxies': return $r('app.media.verga_send');
    case 'profiles': return $r('app.media.verga_file_text');
    case 'tools': return $r('app.media.verga_settings_2');
    case 'connections':
    case 'serviceStatus': return $r('app.media.verga_activity');
    case 'traffic': return $r('app.media.verga_chart_no_axes_column_increasing');
    case 'add':
    case 'join': return $r('app.media.verga_plus');
    case 'signal': return $r('app.media.verga_signal');
    case 'wifi':
    case 'intranet': return $r('app.media.verga_wifi');
    case 'battery': return $r('app.media.verga_battery_full');
    case 'forward': return $r('app.media.verga_chevron_right');
    case 'back': return $r('app.media.verga_chevron_left');
    case 'expand':
    case 'collapse': return $r('app.media.verga_chevron_down');
    case 'direct': return $r('app.media.verga_arrow_up_right');
    case 'upload': return $r('app.media.verga_arrow_up');
    case 'download':
    case 'downloadSpeed': return $r('app.media.verga_arrow_down');
    case 'refresh':
    case 'sync': return $r('app.media.verga_refresh_cw');
    case 'exit':
    case 'network': return $r('app.media.verga_globe_2');
    case 'verified': return $r('app.media.verga_shield_check');
    case 'vpn': return $r('app.media.verga_shield');
    case 'more': return $r('app.media.verga_ellipsis');
    case 'subscription':
    case 'backup':
    case 'import': return $r('app.media.verga_cloud_download');
    case 'link': return $r('app.media.verga_link_2');
    case 'scan': return $r('app.media.verga_scan_line');
    case 'folder': return $r('app.media.verga_folder_open');
    case 'tower': return $r('app.media.verga_radio_tower');
    case 'locate': return $r('app.media.verga_radar');
    case 'addedRules': return $r('app.media.verga_route');
    case 'proxyFilter': return $r('app.media.verga_list_filter');
    case 'record': return $r('app.media.verga_logs');
    case 'terminal': return $r('app.media.verga_terminal');
    case 'info':
    case 'about': return $r('app.media.verga_info');
    case 'memory': return $r('app.media.verga_binary');
    case 'group':
    case 'ruleSets': return $r('app.media.verga_layers');
    case 'lan': return $r('app.media.verga_network');
    case 'search': return $r('app.media.verga_search');
    case 'speedtest':
    case 'speed': return $r('app.media.verga_gauge');
    case 'close': return $r('app.media.verga_x');
    case 'done': return $r('app.media.verga_check');
    case 'selected':
    case 'success': return $r('app.media.verga_circle_check');
    case 'expiry': return $r('app.media.verga_clock_3');
    case 'timer': return $r('app.media.verga_timer');
    case 'latency': return $r('app.media.verga_zap');
    case 'show': return $r('app.media.verga_eye');
    case 'hide': return $r('app.media.verga_eye_off');
    case 'qrCode': return $r('app.media.verga_qr_code');
    case 'manage':
    case 'filter': return $r('app.media.verga_sliders_horizontal');
    case 'paste': return $r('app.media.verga_clipboard_paste');
    case 'switch': return $r('app.media.verga_shuffle');
    case 'night': return $r('app.media.verga_moon');
    case 'devices': return $r('app.media.verga_monitor_smartphone');
    case 'localNode':
    case 'advanced': return $r('app.media.verga_server');
    case 'delete': return $r('app.media.verga_trash_2');
    case 'edit': return $r('app.media.verga_pen_line');
    case 'files': return $r('app.media.verga_files');
    case 'copy': return $r('app.media.verga_copy');
    case 'compass': return $r('app.media.verga_compass');
    case 'power':
    case 'run': return $r('app.media.verga_power');
    case 'arrowLeft': return $r('app.media.verga_arrow_left');
    case 'split': return $r('app.media.verga_split');
    case 'sort': return $r('app.media.verga_arrow_down_up');
    case 'list': return $r('app.media.verga_list');
    case 'flag': return $r('app.media.verga_flag');
    case 'tree': return $r('app.media.verga_list_tree');
    case 'clock': return $r('app.media.verga_clock');
    case 'undo': return $r('app.media.verga_rotate_ccw');
    case 'loading': return $r('app.media.verga_loader_circle');
    case 'jump': return $r('app.media.verga_external_link');
    case 'encrypted': return $r('app.media.verga_lock_keyhole');
    case 'help': return $r('app.media.verga_circle_help');
    case 'theme': return $r('app.media.verga_palette');
    case 'script': return $r('app.media.verga_file_code_2');
    case 'rss': return $r('app.media.verga_rss');
    case 'logs': return $r('app.media.verga_scroll_text');
    case 'cat': return $r('app.media.verga_cat');
    default: return undefined;
  }
}
