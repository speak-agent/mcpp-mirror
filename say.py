# the host says how the program ended and whether it was the host that ended it
p = 'plugin/src/apart.cpp'; s = open(p).read()
def put(a, b):
    global s
    assert s.count(a) == 1, a
    s = s.replace(a, b)
put('if (terminated_ != 0) return head + "the plugin\'s program crashed";',
    'if (terminated_ != 0) return head + std::format("the plugin\'s program crashed (terminated {}, status {}, ended by the host {})", terminated_, status_, ended_by_us_);')
put('            end();\n            kal_process_wait(process_, &status, &terminated);\n',
    '            ended_by_us_ = true;\n            end();\n            kal_process_wait(process_, &status, &terminated);\n')
put('    bool collected_ = false;\n', '    bool collected_ = false;\n    bool ended_by_us_ = false;\n')
open(p, 'w').write(s)
