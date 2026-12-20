local osc8 = require('bureauless.osc8')

return {
  ['passes plain text through'] = function(t)
    t.eq({ { text = 'hello' } }, osc8.new():feed('hello'))
  end,
  ['extracts links terminated by ST and BEL'] = function(t)
    t.eq({
      { text = 'a ' }, { url = 'https://x.y/1' }, { text = 'label' }, { url = '' }, { text = ' b' },
    }, osc8.new():feed('a \27]8;;https://x.y/1\27\\label\27]8;;\7 b'))
  end,
  ['keeps link params out of the url'] = function(t)
    t.eq({ { url = 'https://x.y' } }, osc8.new():feed('\27]8;id=42;https://x.y\27\\'))
  end,
  ['buffers a sequence split across chunks'] = function(t)
    local s = osc8.new()
    t.eq({ { text = 'ab' } }, s:feed('ab\27]8'))
    t.eq({}, s:feed(';;https://split'))
    t.eq({ { url = 'https://split' }, { text = 'x' } }, s:feed('\27\\x'))
  end,
  ['does not hold back unrelated escapes'] = function(t)
    t.eq({ { text = '\27[1mbold' } }, osc8.new():feed('\27[1mbold'))
  end,
  ['strips control characters from the url'] = function(t)
    t.eq({ { url = 'https://x.y/ab' } }, osc8.new():feed('\27]8;;https://x.y/a\1b\27\\'))
  end,
  ['gives up on an oversized unterminated sequence'] = function(t)
    local s, big = osc8.new(), '\27]8;;' .. ('x'):rep(5000)
    t.eq({ { text = big } }, s:feed(big))
    t.eq({ { text = 'after' } }, s:feed('after'))
  end,
}
