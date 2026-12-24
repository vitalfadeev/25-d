/* service/phone/state.d — состояние звонка и backend-заглушка телефонии. */

module service.phone.state;

import cimports;

struct PhoneState {
    int call_active;
    char[PHONE_NUMBER_MAX] active_number;
}

void phone_state_init(PhoneState* st) {
    memset(st, 0, PhoneState.sizeof);
}

void phone_backend_call(PhoneState* st, const(char)* number) {
    snprintf(st.active_number.ptr, st.active_number.length, "%s", number);
    st.call_active = 1;
    fprintf(stderr, "[PhoneService] CALL %s\n", st.active_number.ptr);
}

void phone_backend_hangup(PhoneState* st) {
    if (st.call_active) {
        fprintf(stderr, "[PhoneService] ENDCALL\n");
        st.call_active = 0;
        st.active_number[0] = '\0';
    } else {
        fprintf(stderr, "[PhoneService] ENDCALL (звонок не активен)\n");
    }
}
