package org.openphc.cce.demo.console;

import java.util.LinkedHashMap;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Pattern;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestHeader;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestClientResponseException;

/**
 * The pages' API. Which party's page is served depends on the host it is asked for: Caddy sets
 * {@code X-Demo-Party} to {@code a}, {@code b} or {@code centre} for each domain
 * (deploy/demo/console/Caddyfile). Each party acts only from its own page.
 */
@RestController
public class ConsoleController {

    static final String PARTY_HEADER = "X-Demo-Party";

    private static final Pattern REFERRAL = Pattern.compile("ref-[0-9a-f]{8}");
    private static final Pattern DEVIATION = Pattern.compile("[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}");

    private final ConsoleProperties properties;
    private final SeekerPage seeker;
    private final ProviderPage provider;
    private final CentrePage centre;
    private final ReferralActions actions;
    private final FlagAnswers answers;
    private final ControlJobs jobs;

    public ConsoleController(ConsoleProperties properties, SeekerPage seeker, ProviderPage provider,
            CentrePage centre, ReferralActions actions, FlagAnswers answers, ControlJobs jobs) {
        this.properties = properties;
        this.seeker = seeker;
        this.provider = provider;
        this.centre = centre;
        this.actions = actions;
        this.answers = answers;
        this.jobs = jobs;
    }

    @GetMapping("/api/page")
    public Map<String, Object> page(@RequestHeader(name = PARTY_HEADER, required = false) String header,
            @RequestParam(required = false) String party) {
        String who = party(header, party);
        Map<String, Object> page = new LinkedHashMap<>();
        page.put("party", who);
        page.put("links", properties.links());
        switch (who) {
            case "b" -> page.put("state", provider.state());
            case "centre" -> page.put("state", centre.state());
            default -> {
                page.put("state", seeker.state());
                page.put("job", jobs.current());
            }
        }
        return page;
    }

    @PostMapping("/api/a/referrals")
    public ReferralActions.Result place(@RequestHeader(name = PARTY_HEADER, required = false) String header,
            @RequestParam(required = false) String party) {
        require("a", header, party);
        return actions.place();
    }

    @PostMapping("/api/a/referrals/{referral}/cancel")
    public ReferralActions.Result cancel(@PathVariable String referral,
            @RequestHeader(name = PARTY_HEADER, required = false) String header,
            @RequestParam(required = false) String party) {
        require("a", header, party);
        return actions.cancel(referral(referral));
    }

    @PostMapping("/api/a/referrals/{referral}/missed")
    public ReferralActions.Result missed(@PathVariable String referral,
            @RequestHeader(name = PARTY_HEADER, required = false) String header,
            @RequestParam(required = false) String party) {
        require("a", header, party);
        return actions.missedNow(referral(referral));
    }

    @PostMapping("/api/b/referrals/{referral}/{move}")
    public ReferralActions.Result answer(@PathVariable String referral, @PathVariable String move,
            @RequestHeader(name = PARTY_HEADER, required = false) String header,
            @RequestParam(required = false) String party) {
        require("b", header, party);
        ReferralActions.ProviderMove providerMove;
        try {
            providerMove = ReferralActions.ProviderMove.valueOf(move.toUpperCase(Locale.ROOT));
        } catch (IllegalArgumentException e) {
            throw new IllegalArgumentException("no such move: " + move);
        }
        return actions.provider(referral(referral), providerMove);
    }

    @PostMapping("/api/b/flags/{deviation}/{status}")
    public FlagAnswers.Answer answerFlag(@PathVariable String deviation, @PathVariable String status,
            @RequestHeader(name = PARTY_HEADER, required = false) String header,
            @RequestParam(required = false) String party) {
        require("b", header, party);
        if (!DEVIATION.matcher(deviation).matches()) {
            throw new IllegalArgumentException("not a deviation id: " + deviation);
        }
        return answers.send(deviation, status.toUpperCase(Locale.ROOT));
    }

    @PostMapping("/api/jobs/{name}")
    public ControlJobs.Job job(@PathVariable String name,
            @RequestHeader(name = PARTY_HEADER, required = false) String header,
            @RequestParam(required = false) String party) {
        require("a", header, party);
        ControlJobs.Job job = jobs.request(name);
        if ("reset".equals(name)) {
            answers.clear();
        }
        return job;
    }

    @ExceptionHandler(IllegalArgumentException.class)
    ResponseEntity<Map<String, String>> badRequest(IllegalArgumentException e) {
        return error(HttpStatus.BAD_REQUEST, e.getMessage());
    }

    @ExceptionHandler(IllegalStateException.class)
    ResponseEntity<Map<String, String>> conflict(IllegalStateException e) {
        return error(HttpStatus.CONFLICT, e.getMessage());
    }

    @ExceptionHandler(RestClientResponseException.class)
    ResponseEntity<Map<String, String>> stubRefused(RestClientResponseException e) {
        return error(HttpStatus.BAD_GATEWAY, e.getStatusCode() + " " + e.getResponseBodyAsString());
    }

    @ExceptionHandler(RestClientException.class)
    ResponseEntity<Map<String, String>> stubDown(RestClientException e) {
        return error(HttpStatus.BAD_GATEWAY, e.getMessage());
    }

    @ExceptionHandler(RuntimeException.class)
    ResponseEntity<Map<String, String>> failed(RuntimeException e) {
        return error(HttpStatus.INTERNAL_SERVER_ERROR, e.getClass().getSimpleName() + ": " + e.getMessage());
    }

    /** The party Caddy named; without Caddy (on the console's own port), the one asked for, or A. */
    private static String party(String header, String asked) {
        String who = header != null ? header : asked != null ? asked : "a";
        return switch (who) {
            case "a", "b", "centre" -> who;
            default -> throw new IllegalArgumentException("no party " + who);
        };
    }

    private static void require(String expected, String header, String asked) {
        if (!expected.equals(party(header, asked))) {
            throw new IllegalArgumentException("only facility " + expected.toUpperCase(Locale.ROOT)
                    + "'s page can do that");
        }
    }

    private static String referral(String id) {
        if (!REFERRAL.matcher(id).matches()) {
            throw new IllegalArgumentException("not a referral id: " + id);
        }
        return id;
    }

    private static ResponseEntity<Map<String, String>> error(HttpStatus status, String message) {
        return ResponseEntity.status(status).body(Map.of("error", message == null ? status.toString() : message));
    }
}
