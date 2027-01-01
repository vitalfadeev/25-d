#!/bin/sh

file demo                  # тип файла, архитектура
ldd demo                   # какие разделяемые библиотеки используются
size demo                  # размер секций (text, data, bss)
readelf -S demo | grep -E 'Name|text|data|rodata|debug|symtab'  # детализация по секциям
