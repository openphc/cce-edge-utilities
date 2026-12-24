package org.openphc.cce.demo.console;

import java.nio.file.Path;

import org.springframework.boot.context.properties.ConfigurationProperties;

/**
 * Where the console finds each party.
 *
 * @param a          facility A, the seeker: its HMIS stub, which runs the scenarios, and its edge's database
 * @param b          facility B, the provider
 * @param centre     the centre: its HMIS stub only; it has no edge
 * @param patient    the patient data the stubs put in every Beckn message, which the privacy check searches for
 * @param controlDir the folder shared with the server's demo-control service, which runs the jobs
 * @param links      each party's page, for the links between them
 */
@ConfigurationProperties("console")
public record ConsoleProperties(Facility a, Facility b, Centre centre, Patient patient, Path controlDir,
        Links links) {

    /** A facility: its HMIS stub, its ONIX as the console reaches it, its edge's database and its subscriber id. */
    public record Facility(String stubUrl, String onixUrl, String dbUrl, String dbUser, String dbPassword,
            String participantId) {
    }

    public record Centre(String stubUrl, String participantId) {
    }

    public record Patient(String name, String identifier) {
    }

    public record Links(String a, String b, String centre) {
    }
}
