/^    connection\.clamp_deadline();$/c\
    let original = connection.phase;\
    connection.phase = Phase::Header;\
    connection.clamp_deadline();\
    connection.phase = original;
