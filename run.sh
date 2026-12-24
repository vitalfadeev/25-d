#!/bin/sh
# sudo usermod -aG video,input $USER

make run
killall contact_service
killall phone_service
killall gui_server
