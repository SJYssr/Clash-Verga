export function serviceIconResource(key: string): Resource {
  switch (key) {
    case 'cloud': return $r('app.media.verga_service_cloud');
    case 'video': return $r('app.media.verga_service_video');
    case 'music': return $r('app.media.verga_service_music');
    case 'code': return $r('app.media.verga_service_code');
    case 'chat': return $r('app.media.verga_service_chat');
    case 'game': return $r('app.media.verga_service_game');
    case 'star': return $r('app.media.verga_service_star');
    default: return $r('app.media.verga_globe_2');
  }
}
