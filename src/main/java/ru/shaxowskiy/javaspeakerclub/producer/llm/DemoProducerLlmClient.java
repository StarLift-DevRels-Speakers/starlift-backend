package ru.shaxowskiy.javaspeakerclub.producer.llm;

import lombok.RequiredArgsConstructor;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.stereotype.Component;
import ru.shaxowskiy.javaspeakerclub.audience.fit.AudienceFitDraft;
import ru.shaxowskiy.javaspeakerclub.audience.profile.EventAudienceProfileDraft;
import ru.shaxowskiy.javaspeakerclub.producer.ProducerJson;
import ru.shaxowskiy.javaspeakerclub.producer.model.SpeakerSnapshot;
import ru.shaxowskiy.javaspeakerclub.producer.matching.model.EventAnalysisDraft;
import ru.shaxowskiy.javaspeakerclub.producer.matching.service.RecommendationSummaryWriter;
import ru.shaxowskiy.javaspeakerclub.producer.model.ProducerPlanDraft;

import java.util.List;
import java.util.Map;

@Component
@RequiredArgsConstructor
@ConditionalOnProperty(name = "app.integrations.mock", havingValue = "true")
public class DemoProducerLlmClient implements ProducerLlmClient {

    private final ProducerJson json;

    @Override
    public ProducerPlanDraft generatePlan(String systemPrompt, String userMessage) {
        String marker = "Снимок данных спикера:\n";
        int start = userMessage.indexOf(marker);
        var snapshot = json.read(userMessage.substring(start + marker.length()), SpeakerSnapshot.class);
        var steps = snapshot.talks().stream().limit(1)
                .map(talk -> new ProducerPlanDraft.Step("Подготовить практический пример",
                        "Демонстрационный шаг на основе доклада",
                        snapshot.generatedOn().plusDays(14).toString(),
                        List.of(new ProducerPlanDraft.Evidence("TALK", talk.id()))))
                .toList();
        return new ProducerPlanDraft("Демо: подготовьте практический доклад и соберите обратную связь",
                List.of(), List.of(), steps);
    }

    @Override
    public <T> T generate(String systemPrompt, String userMessage, Class<T> type, Integer maxTokens) {
        Object response = switch (type.getSimpleName()) {
            case "EventAudienceProfileDraft" -> new EventAudienceProfileDraft(
                    "Демо: аудитория ждёт практических примеров и ясного объяснения", "practitioners",
                    "Практикующие разработчики", "Демонстрационный профиль", Map.of(), null, null,
                    Map.of("mid", 70, "senior", 30), List.of("Разработчики"), List.of("ИТ"),
                    List.of("Практические примеры"), List.of(), List.of(), "medium", List.of());
            case "AudienceFitDraft" -> new AudienceFitDraft("fits",
                    "Демо: добавьте практический пример и короткое резюме для слушателей",
                    List.of("level", "relevance", "expectations", "knowledge", "presentation", "turnoffs").stream()
                            .map(key -> new AudienceFitDraft.Criterion(key, 8, "Демонстрационная оценка"))
                            .toList(), List.of(), List.of());
            case "EventAnalysisDraft" -> new EventAnalysisDraft(Map.of(), List.of(), List.of());
            case "Draft" -> new RecommendationSummaryWriter.Draft(List.of());
            default -> throw new IllegalArgumentException("Unsupported demo response type: " + type.getName());
        };
        return type.cast(response);
    }

    @Override
    public String modelName() {
        return "demo";
    }
}
