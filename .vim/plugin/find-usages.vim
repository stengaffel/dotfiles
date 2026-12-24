let s:sessions = get(s:, 'sessions', {})
let s:scratch2origin = get(s:, 'scratch2origin', {})

function! s:open_scratch_menu(matching_options, options, callback_func) abort
    let l:origin_winid = win_getid()

    if has_key(s:sessions, l:origin_winid)
            \ && win_id2win(s:sessions[l:origin_winid].scratch_winid) > 0
        call s:close_scratch_window(0)
    endif
    botright new

    let l:scratch_winid = win_getid()
    let s:sessions[l:origin_winid] = {
        \ 'origin_winid': l:origin_winid,
        \ 'scratch_winid': l:scratch_winid,
        \ 'options': s:initialize_options(a:options),
        \ 'filtered_options': [],
        \ 'matching_options': {'pattern': a:matching_options[0],
        \                      'use_word_boundary': a:matching_options[1]},
        \ 'callback_func': a:callback_func,
        \ 'state': {"max_len": -1,
        \           "one_line_per_file": 0,
        \           "use_full_filepaths": 0}
        \ }
    let s:scratch2origin[l:scratch_winid] = l:origin_winid

    setlocal filetype=mypopup
    setlocal buftype=nofile
    setlocal bufhidden=wipe
    setlocal noswapfile
    setlocal nobuflisted
    setlocal nomodified
    setlocal nomodifiable
    setlocal readonly

    setlocal number
    setlocal relativenumber
    setlocal cursorline

    call s:update_menu()

    let l:height = max([20, min([len(a:options), 30])])
    execute 'resize ' . l:height

    nnoremap <buffer> <silent> <cr> :call <SID>submit_selection()<cr>
    nnoremap <buffer> <silent> q :call <SID>close_scratch_window(1)<cr>

    function! s:toggle_menu_options(one_line_per_file, use_full_filepaths) abort
        let l:origin_winid = s:scratch2origin[win_getid()]
        if a:one_line_per_file
            let s:sessions[l:origin_winid].state.one_line_per_file =
                \ !s:sessions[l:origin_winid].state.one_line_per_file
        endif
        if a:use_full_filepaths
            let s:sessions[l:origin_winid].state.use_full_filepaths =
                \ !s:sessions[l:origin_winid].state.use_full_filepaths
        endif
        call s:update_menu()
    endfunction
    nnoremap <buffer> <silent> f :call <SID>toggle_menu_options(1, 0)<cr>
    nnoremap <buffer> <silent> p :call <SID>toggle_menu_options(0, 1)<cr>
    echom len(s:sessions) . ', ' . len(s:scratch2origin)
endfunction

function! s:initialize_options(options) abort
    function! s:build_option(_, val) abort
        let l:matches = matchlist(a:val, '\v^(%([^:]*/)?([^:/]+)):([0-9]+):%([0-9]+:)?(.*)')
        return {
            \ 'full_option': a:val,
            \ 'full_filepath': l:matches[1],
            \ 'filename': l:matches[2],
            \ 'linenr': str2nr(l:matches[3]),
            \ 'matched_line': trim(l:matches[4]),
            \ }
    endfunction
    let l:new_options = map(a:options, function('s:build_option'))
    call sort(l:new_options, {a, b ->
        \ a.filename < b.filename ? -1 : a.filename > b.filename ? 1 :
        \ a.linenr < b.linenr ? -1 : a.linenr > b.linenr ? 1 : 0
        \ })
    return l:new_options
endfunction

function! s:update_menu() abort
    let l:winid = win_getid()
    let l:origin_winid = has_key(s:sessions, l:winid) ? l:winid : s:scratch2origin[l:winid]
    let s:location_format_pattern = '\v([^:/]+:%([0-9]+:){1,2})'
    if s:sessions[l:origin_winid].state.use_full_filepaths
        let s:location_format_pattern = '\v^([^:]+:%([0-9]+:){1,2})'
    endif
    function! s:format_line(idx, val) abort
        let matches = matchlist(a:val.full_option, s:location_format_pattern . '(.*)')
        return printf('%-' . (s:sessions[s:scratch2origin[win_getid()]].state.max_len+1) . 's',
            \ matches[1]) . trim(matches[2])
    endfunction
    let s:sessions[l:origin_winid].state.max_len =
        \ max(map(copy(s:sessions[l:origin_winid].options), {idx, val -> strdisplaywidth(
        \ matchstr(val.full_option, s:location_format_pattern))}))
    let l:options = copy(s:sessions[l:origin_winid].options)
    if s:sessions[l:origin_winid].state.one_line_per_file
        function! s:filter_duplicate_filepaths(seen, val) abort
            let l:key = string(a:val.full_filepath)
            if has_key(a:seen, l:key)
                return 0
            endif
            let a:seen[l:key] = 1
            return 1
        endfunction
        let l:seen_filepaths = {}
        call filter(l:options, {_, val -> s:filter_duplicate_filepaths(l:seen_filepaths, val)})
    endif
    let s:sessions[l:origin_winid].filtered_options = deepcopy(l:options)
    call map(l:options, function('s:format_line'))

    let l:current_line = line('.')

    setlocal modifiable noreadonly
    call deletebufline('%', 2, '$')
    call setline(1, l:options)
    setlocal nomodifiable readonly

    call cursor(l:current_line, 0)
endfunction

function! s:close_scratch_window(return_to_origin) abort
    let l:winid = win_getid()
    let l:origin_winid = has_key(s:sessions, l:winid) ? l:winid : s:scratch2origin[l:winid]
    if a:return_to_origin
        call win_gotoid(s:sessions[l:origin_winid].origin_winid)
    endif
    call win_execute(s:sessions[l:origin_winid].scratch_winid, 'bwipeout!')
    call remove(s:scratch2origin, s:sessions[l:origin_winid].scratch_winid)
    call remove(s:sessions, l:origin_winid)
endfunction

function! s:submit_selection() abort
    let l:session = s:sessions[s:scratch2origin[win_getid()]]
    let l:line = line('.')
    let l:selection = l:session.filtered_options[l:line - 1]
    let l:Callback = l:session.callback_func

    if win_gotoid(l:session.origin_winid)
        "call win_execute(l:session.scratch_winid, 'bwipeout!')
        call s:close_scratch_window(0)
        call l:Callback(l:selection.full_option)
    endif
endfunction

function! s:extract_file_location(option_str) abort
    let l:matches = matchlist(a:option_str, '\v^([^:]+):([0-9]+):([0-9]+)')
    if empty(l:matches)
        let l:matches = matchlist(a:option_str, '\v^([^:]+):([0-9]+)')
    endif
    if empty(l:matches)
        throw 'Could not extract file location from option: ' . a:option_str
    endif
    return {
        \ 'filename': l:matches[1],
        \ 'line': l:matches[2],
        \ 'column': len(l:matches) > 3 ? l:matches[3] : "",
        \ }
endfunction

function! s:scratch_open_file(option_str) abort
    let l:file_location = s:extract_file_location(a:option_str)
    execute 'edit ' . l:file_location.filename

    if file_location.line
        call cursor(file_location.line, file_location.column)
    endif
    normal! zz
endfunction

function! FindUsages(pattern, use_word_boundary) abort
    let l:command = ""
    let l:extra_flags = a:use_word_boundary ? '-w ' : ''
    if executable('rg')
        let l:command = "rg --hidden --vimgrep -F " . l:extra_flags . shellescape(a:pattern)
    else
        let l:command = "grep -FInr " . l:extra_flags . shellescape(a:pattern)
    endif
    let l:options = systemlist(l:command)
    if empty(l:options)
        throw 'Could not find matches for pattern: ' . a:pattern
    endif
    echom ' ' . l:command
    call s:open_scratch_menu([a:pattern, a:use_word_boundary], l:options,
        \ function('s:scratch_open_file'))
endfunction


" ========== AUTO COMMANDS ==========
function! s:apply_basic_syntax_highlighting() abort
    syntax match MyPopupFileName /\v^\zs[^:]+/ nextgroup=MyPopupLineNr
    highlight link MyPopupFileName Boolean

    syntax match MyPopupLineNr /\v:[0-9]+:/ contained nextgroup=MyPopupColNr
    highlight link MyPopupLineNr String

    syntax match MyPopupColNr /\v[0-9]+\ze:/ contained
    highlight link MyPopupColNr Constant

    let l:match_pattern = ''
    if s:sessions[s:scratch2origin[win_getid()]].matching_options.use_word_boundary
        let l:match_pattern = '\V\<' . escape(
            \ s:sessions[s:scratch2origin[win_getid()]].matching_options.pattern, '/') . '\>'
    else
        let l:match_pattern = '\V' . escape(
            \ s:sessions[s:scratch2origin[win_getid()]].matching_options.pattern, '/')
    endif
    execute 'syntax match MyPopupMatch /' . l:match_pattern . '/'
    highlight link MyPopupMatch Function
endfunction

function! s:setup_footer_update() abort
    function! s:update_footer() abort
        let &l:statusline = '%#HLStatusLineNormal# ' .
            \ s:sessions[s:scratch2origin[win_getid()]].filtered_options[line('.')-1].full_filepath
            \ . '%=   %5.l/%L %P, %3.c '
        redrawstatus
    endfunction
    autocmd CursorMoved <buffer> call s:update_footer()
endfunction

augroup mypopup_augroup
    autocmd!
    autocmd FileType mypopup call s:apply_basic_syntax_highlighting()
    autocmd FileType mypopup call s:setup_footer_update()
augroup END
" ===================================
