import 'package:mqtt_client/mqtt_server_client.dart';

MqttServerClient publicBroker(String id) => MqttServerClient.withPort(
  'broker.emqx.io',
  id,
  8883,
  maxConnectionAttempts: 1,
)..secure = true;
