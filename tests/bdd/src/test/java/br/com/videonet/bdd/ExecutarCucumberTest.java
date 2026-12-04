package br.com.videonet.bdd;

import static io.cucumber.junit.platform.engine.Constants.GLUE_PROPERTY_NAME;
import static io.cucumber.junit.platform.engine.Constants.PLUGIN_PROPERTY_NAME;

import org.junit.platform.suite.api.ConfigurationParameter;
import org.junit.platform.suite.api.IncludeEngines;
import org.junit.platform.suite.api.SelectPackages;
import org.junit.platform.suite.api.Suite;

/** Executa todas as funcionalidades em {@code src/test/resources/funcionalidades}. */
@Suite
@IncludeEngines("cucumber")
@SelectPackages("funcionalidades")
@ConfigurationParameter(key = GLUE_PROPERTY_NAME, value = "br.com.videonet.bdd")
@ConfigurationParameter(
    key = PLUGIN_PROPERTY_NAME,
    value = "pretty, html:target/cucumber/relatorio.html, junit:target/cucumber/resultado.xml")
class ExecutarCucumberTest {}
