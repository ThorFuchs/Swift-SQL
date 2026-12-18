#ifndef SWIFT_SQL_ALLOCATION_WINDOW_H
#define SWIFT_SQL_ALLOCATION_WINDOW_H

/* Test-only marker; returns zero when the required interposer is absent. */
int swift_sql_window_begin(void);
int swift_sql_window_end(void);

#endif
