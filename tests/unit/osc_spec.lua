local osc = require('bureauless.osc')

return {
  ['passes plain text through'] = function(t)
    t.eq({ { text = 'hello' } }, osc.new():feed('hello'))
  end,
  ['extracts links terminated by ST and BEL'] = function(t)
    t.eq({
      { text = 'a ' }, { url = 'https://x.y/1' }, { text = 'label' }, { url = '' }, { text = ' b' },
    }, osc.new():feed('a \27]8;;https://x.y/1\27\\label\27]8;;\7 b'))
  end,
  ['keeps link params out of the url'] = function(t)
    t.eq({ { url = 'https://x.y' } }, osc.new():feed('\27]8;id=42;https://x.y\27\\'))
  end,
  ['buffers a sequence split across chunks'] = function(t)
    local s = osc.new()
    t.eq({ { text = 'ab' } }, s:feed('ab\27]8'))
    t.eq({}, s:feed(';;https://split'))
    t.eq({ { url = 'https://split' }, { text = 'x' } }, s:feed('\27\\x'))
  end,
  ['does not hold back unrelated escapes'] = function(t)
    t.eq({ { text = '\27[1mbold' } }, osc.new():feed('\27[1mbold'))
  end,
  ['strips control characters from the url'] = function(t)
    t.eq({ { url = 'https://x.y/ab' } }, osc.new():feed('\27]8;;https://x.y/a\1b\27\\'))
  end,
  ['gives up on an oversized unterminated sequence'] = function(t)
    local s, big = osc.new(), '\27]8;;' .. ('x'):rep(5000)
    t.eq({ { text = big } }, s:feed(big))
    t.eq({ { text = 'after' } }, s:feed('after'))
  end,
  ['extracts clipboard writes (OSC 52) with their text'] = function(t)
    t.eq({ { text = 'a' }, { clip = 'aGk=' }, { text = 'b' } }, osc.new():feed('a\27]52;c;aGk=\7b'))
    t.eq({ { clip = 'eA==' } }, osc.new():feed('\27]52;;eA==\27\\'))
  end,
  ['drops clipboard reads, which would answer with its content'] = function(t)
    t.eq({ { text = 'x' } }, osc.new():feed('\27]52;c;?\7x'))
  end,
  ['buffers a long clipboard write split across chunks'] = function(t)
    local s, big = osc.new(), ('QUFB'):rep(5000)
    t.eq({}, s:feed('\27]5'))
    t.eq({}, s:feed('2;c;' .. big))
    t.eq({ { clip = big } }, s:feed('\7'))
  end,
  ['links can be left in the stream for the emulator'] = function(t)
    t.eq({ { text = 'a\27]8;;u\7b' }, { clip = 'eA==' } }, osc.new({ links = false }):feed('a\27]8;;u\7b\27]52;c;eA==\7'))
  end,
}
