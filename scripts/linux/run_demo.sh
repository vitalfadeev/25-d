#!/bin/sh
# sudo usermod -aG video,input $USER

killall contact_service phone_service gui_server
make run_demo
killall contact_service phone_service gui_server
