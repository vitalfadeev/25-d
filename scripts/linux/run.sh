#!/bin/sh
# sudo usermod -aG video,input $USER

killall contact_service phone_service gui_server contacts call new_contact
make run
killall contact_service phone_service gui_server contacts call new_contact
