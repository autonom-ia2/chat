# Trazer para o painel as conversas do período em que o WhatsApp da caixa ficou desconectado (#3326). As mensagens entram com a
# data delas e em silêncio: nada vai ao cliente, e nada avisa, aciona ou atribui ninguém.
#
# O caminho: a pessoa pede (Pedir), a fila manda o conector ler o que o motor guardou (Fila, Entrega), ele devolve uma mensagem
# por vez numa rota só dele (Gravar), e no fim as conversas são arrumadas (Arrumar). Desfazer é tarefa nossa, sem tela.
module Waha::Trazidas
  # O que o motor declara quando sabe ler o histórico (Waha::EngineCapabilities.signals).
  CAPACIDADE = 'history_import'.freeze
  # Trazer conversas vale em toda caixa (#3458, decisão do Rodrigo em 07/12/2026). Esta chave em
  # `channel.additional_attributes` só serve para desligar uma caixa: com o booleano `false` ('false'::jsonb, não o texto
  # "false") a opção some dela. Só o servidor grava, por psql; a API de caixas não a cria nem a troca (Waha::DadosDoConector).
  LIBERADA = 'trazer_conversas_liberada'.freeze
  LIMITE = 90.days
  # Depois da volta, o celular ainda está mandando o histórico ao motor.
  ASSENTAR = 10.minutes
  # Por quanto tempo a tela mostra o resultado: quem pediu na sexta ainda o vê na segunda.
  RESULTADO = 3.days
  # Fora do Guia (`Guide::Acoes::FORA_DO_GUIA`): as duas do conector não são ação de ninguém, e as da tela ficam
  # escondidas até um motor declarar a função.
  FORA_DO_GUIA = ['GET waha_inboxes/:inbox_id/trazida', 'POST waha_inboxes/:inbox_id/trazida',
                  'POST waha_inboxes/:inbox_id/trazida/continuar', 'POST waha_inboxes/:inbox_id/trazidas/:id/mensagens',
                  'POST waha_inboxes/:inbox_id/trazidas/:id/fim'].freeze

  # O pedido não cabe. O código vai para a tela.
  class Recusa < StandardError; end
end
