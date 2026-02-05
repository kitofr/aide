" airline/extensions/aide.vim - vim-airline extension for aide.nvim
" Shows Aide mode and status in your global airline bar

scriptencoding utf-8

" Prevent double-load
if exists('g:loaded_airline_aide')
  finish
endif
let g:loaded_airline_aide = 1

function! airline#extensions#aide#init(ext) abort
  " Register the Aide section with airline
  call airline#parts#define_function('aide_mode', 'airline#extensions#aide#mode')
  call airline#parts#define_function('aide_model', 'airline#extensions#aide#model')
  call airline#parts#define_condition('aide_mode', 'airline#extensions#aide#is_active()')
  call airline#parts#define_condition('aide_model', 'airline#extensions#aide#is_active()')

  " Add to section_x by default (right side, before filetype)
  let g:airline_section_x = airline#section#create_right([
        \ 'aide_mode', 'aide_model', 'filetype'])

  " For Aide panel buffers, override the whole statusline
  call a:ext.add_statusline_func('airline#extensions#aide#apply')
  call a:ext.add_inactive_statusline_func('airline#extensions#aide#inactive')
endfunction

function! airline#extensions#aide#is_active() abort
  try
    return luaeval('require("aide.statusline").is_active()')
  catch
    return 0
  endtry
endfunction

function! airline#extensions#aide#mode() abort
  try
    return luaeval('require("aide.statusline").component()')
  catch
    return ''
  endtry
endfunction

function! airline#extensions#aide#model() abort
  try
    return luaeval('require("aide.statusline").model_name()')
  catch
    return ''
  endtry
endfunction

" Override statusline for Aide panel buffers
function! airline#extensions#aide#apply(...) abort
  let l:bufname = bufname('%')
  if l:bufname =~# '^aide://'
    " Let the window-local statusline we set in Lua take over
    return 0
  endif
  return 0
endfunction

" Inactive window handler
function! airline#extensions#aide#inactive(...) abort
  let l:bufname = bufname('%')
  if l:bufname =~# '^aide://'
    return 0
  endif
  return 0
endfunction
