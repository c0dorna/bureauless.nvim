std = 'luajit'
globals = { 'vim' }
max_line_length = 120
self = false -- methods that do not use `self` keep the method form
files['tests'] = { max_line_length = false } -- screen rows and key sequences read better whole
