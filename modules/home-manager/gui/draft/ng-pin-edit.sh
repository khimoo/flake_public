export SDL_VIDEO_DRIVER=wayland SDL_APP_ID=ng-pin-edit
exec ng -f --geometry 64x18 -- \
    --cmd 'let g:ng_pin = 1' \
    -c 'set nonumber norelativenumber laststatus=0 wrap linebreak noundofile' \
    -- "$1"
