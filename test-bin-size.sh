#!/bin/sh

file app_client                  # тип файла, архитектура
ldd app_client                   # какие разделяемые библиотеки используются
size app_client                  # размер секций (text, data, bss)
readelf -S app_client | grep -E 'Name|text|data|rodata|debug|symtab'  # детализация по секциям
