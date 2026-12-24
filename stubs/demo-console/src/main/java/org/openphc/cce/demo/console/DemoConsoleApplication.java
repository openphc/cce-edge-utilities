package org.openphc.cce.demo.console;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.properties.ConfigurationPropertiesScan;

/** The demonstration in a browser: one page for each party (build.gradle). */
@SpringBootApplication
@ConfigurationPropertiesScan
public class DemoConsoleApplication {

    public static void main(String[] args) {
        SpringApplication.run(DemoConsoleApplication.class, args);
    }
}
