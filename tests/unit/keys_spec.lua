local keys = require('neo-claude.keys')

return {
  ['plain and named keys'] = function(t)
    t.eq('x', keys.encode('x'))
    t.eq('\r', keys.encode('<CR>'))
    t.eq('\27[A', keys.encode('<Up>'))
    t.eq('<', keys.encode('<lt>'))
  end,
  ['modifiers'] = function(t)
    t.eq('\27[Z', keys.encode('<S-Tab>'))
    t.eq('\27p', keys.encode('<M-p>'))
    t.eq('\27t', keys.encode('<A-t>'))
    t.eq('\3', keys.encode('<C-c>'))
    t.eq('\28', keys.encode('<C-\\>'))
    t.eq('\27[1;5H', keys.encode('<C-Home>'))
    t.eq('\27[1;5F', keys.encode('<C-End>'))
  end,
  ['sequences'] = function(t)
    t.eq('ab\r', keys.encode('ab<CR>'))
  end,
  ['unknown keys are rejected'] = function(t)
    t.eq(nil, keys.encode('<LeftMouse>'))
  end,
}
