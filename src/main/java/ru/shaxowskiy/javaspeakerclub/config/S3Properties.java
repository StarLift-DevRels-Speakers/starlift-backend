package ru.shaxowskiy.javaspeakerclub.config;

import lombok.Getter;
import lombok.Setter;
import org.springframework.boot.context.properties.ConfigurationProperties;

@Getter
@Setter
@ConfigurationProperties(prefix = "s3")
public class S3Properties {

    private String endpoint;
    private String publicEndpoint;
    private boolean relativePublicUrls;
    private String publicUrlPrefix = "";
    private String region;
    private String accessKey;
    private String secretKey;
    private String bucket;
}
