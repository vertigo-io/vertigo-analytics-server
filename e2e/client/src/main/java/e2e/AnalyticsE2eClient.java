package e2e;

import io.vertigo.core.analytics.AnalyticsManager;
import io.vertigo.core.node.AutoCloseableNode;
import io.vertigo.core.node.Node;
import io.vertigo.core.node.config.BootConfig;
import io.vertigo.core.node.config.NodeConfig;
import io.vertigo.core.param.Param;
import io.vertigo.core.plugins.param.env.EnvParamPlugin;

/**
 * Vertigo application sending traces to vertigo-analytics-server through SocketLoggerAnalyticsConnectorPlugin.
 * The connector is configured from env vars, as in a real application :
 * ANALYTICS_HOST, ANALYTICS_PORT, ANALYTICS_JSON, ANALYTICS_COMPRESS, APP_ENV_NAME, JETTY_NODE_NAME.
 * <p>
 * Args : &lt;count&gt; [category]. Each trace (category, default "test") contains one "sql" child trace.
 * Data goes to the bucket "analytics-e2e-&lt;APP_ENV_NAME in lower case&gt;".
 */
public final class AnalyticsE2eClient {

	public static void main(final String[] args) throws Exception {
		final int count = Integer.parseInt(args[0]);
		final String category = args.length > 1 ? args[1] : "test";
		final NodeConfig nodeConfig = NodeConfig.builder()
				.withAppName("analytics-e2e")
				.withBoot(BootConfig.builder()
						.withLocales("fr_FR")
						.addPlugin(EnvParamPlugin.class)
						.withSocketLoggerAnalyticsConnector(
								Param.of("hostNameParam", "ANALYTICS_HOST"),
								Param.of("portParam", "ANALYTICS_PORT"),
								Param.of("nodeNameParam", "JETTY_NODE_NAME"),
								Param.of("envNameParam", "APP_ENV_NAME"),
								Param.of("batchSize", "5"),
								Param.of("jsonLayoutParam", "ANALYTICS_JSON"),
								Param.of("compressOutputStreamParam", "ANALYTICS_COMPRESS"))
						.build())
				.build();
		try (AutoCloseableNode node = new AutoCloseableNode(nodeConfig)) {
			final AnalyticsManager analyticsManager = Node.getNode().getComponentSpace().resolve(AnalyticsManager.class);
			for (int i = 0; i < count; i++) {
				final int n = i;
				analyticsManager.trace(category, "/e2e/request", tracer -> {
					tracer.setMeasure("e2e_index", n);
					analyticsManager.trace("sql", "select e2e", sqlTracer -> sqlTracer.incMeasure("rows", 3));
				});
			}
			System.out.println("SENT " + count + " " + category + " traces");
			Thread.sleep(3000); // let the connector daemon send the batches
		}
	}
}
