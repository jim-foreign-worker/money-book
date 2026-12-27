# Mac 설치 창(DMG)의 모양. tool/mac_release.sh 가 dmgbuild 로 읽는다.
#   dmgbuild -s tool/dmg/settings.py -D app=<MoneyBook.app> -D background=<background.tiff> MoneyBook <결과.dmg>
# Finder(AppleScript)로 꾸미는 도구는 macOS 27 에서 배경·아이콘 자리가 저장되지 않아 쓰지 않는다.
# 아이콘 자리를 바꾸면 draw_background.py 의 PANEL 도 맞춘다.
files = [defines['app']]  # noqa: F821 (dmgbuild 가 넣어 준다)
symlinks = {'Applications': '/Applications'}
background = defines['background']  # noqa: F821
default_view = 'icon-view'
window_rect = ((200, 200), (540, 568))
show_toolbar = show_sidebar = show_status_bar = show_tab_view = show_pathbar = False
icon_size = 120
text_size = 13
arrange_by = None
icon_locations = {'MoneyBook.app': (270, 130), 'Applications': (270, 400)}
filesystem = 'HFS+'
format = 'UDZO'
