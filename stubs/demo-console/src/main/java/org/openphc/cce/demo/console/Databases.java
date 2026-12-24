package org.openphc.cce.demo.console;

import javax.sql.DataSource;

import com.zaxxer.hikari.HikariDataSource;

import org.springframework.beans.factory.annotation.Qualifier;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.jdbc.core.simple.JdbcClient;

/** The two edges' databases. The console starts while they are down, and survives their reset. */
@Configuration
public class Databases {

    @Bean
    DataSource dataSourceA(ConsoleProperties properties) {
        return dataSource("a", properties.a());
    }

    @Bean
    DataSource dataSourceB(ConsoleProperties properties) {
        return dataSource("b", properties.b());
    }

    @Bean
    JdbcClient databaseA(@Qualifier("dataSourceA") DataSource dataSource) {
        return JdbcClient.create(dataSource);
    }

    @Bean
    JdbcClient databaseB(@Qualifier("dataSourceB") DataSource dataSource) {
        return JdbcClient.create(dataSource);
    }

    private static DataSource dataSource(String name, ConsoleProperties.Facility facility) {
        HikariDataSource dataSource = new HikariDataSource();
        dataSource.setPoolName("edge-" + name);
        dataSource.setJdbcUrl(facility.dbUrl());
        dataSource.setUsername(facility.dbUser());
        dataSource.setPassword(facility.dbPassword());
        dataSource.setMaximumPoolSize(3);
        dataSource.setConnectionTimeout(3_000);
        dataSource.setInitializationFailTimeout(-1);
        return dataSource;
    }
}
