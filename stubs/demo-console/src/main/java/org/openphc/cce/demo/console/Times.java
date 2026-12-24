package org.openphc.cce.demo.console;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.OffsetDateTime;

/** Times as the pages take them: ISO-8601 text, or null. */
final class Times {

    private Times() {
    }

    static String of(ResultSet row, String column) throws SQLException {
        OffsetDateTime time = row.getObject(column, OffsetDateTime.class);
        return time == null ? null : time.toInstant().toString();
    }
}
