# Uma leitura da conta que o Guia mede sozinho, com um gatilho numérico (#935).
#
# O Guia só falava quando chamado: uma automação disparando 40 vezes ou uma conexão caída só
# apareciam quando já tinham virado prejuízo. A vigia é o "me avisa se…": a mesma leitura que o Guia
# faz com `ler_da_conta`, um número tirado dela (`medida`) e o limite que vale um aviso (`gatilho`).
# Cenário novo é dado (uma vigia nova), nunca código.
#
# A leitura sai com a permissão de quem criou a vigia, sempre um administrador. Quem deixa de ser
# administrador passa as vigias a outro administrador no pulso seguinte (`Pulso`).
#
# O formato de `leitura`, `gatilho` e `para_quem` mora nos esquemas abaixo: o Guia lê esses esquemas
# no `formato_da_acao` de `POST autonomia/vigias` e confere o corpo antes de gravar.
class Autonomia::Guide::Vigia < ApplicationRecord
  self.table_name = 'autonomia_guide_vigias'

  TETO_POR_CONTA = 20
  ORIGENS = %w[pessoa padrao].freeze
  GRAVIDADES = %w[info agir urgente].freeze
  MEDIDAS = %w[contagem soma maior valor].freeze
  # A média só vale depois de alguns dias: antes disso, "3× a média" dispararia por qualquer coisa.
  HISTORICO_MINIMO = 3.days
  # A média acompanha a última semana de medições (a cada 15 min).
  AMOSTRAS_NA_MEDIA = 7 * 24 * 4
  JANELA_PADRAO_HORAS = 24

  # Quanto a vigia sem dono espera uma leitura que falha, antes de ser desligada (#4081). Conta só o tempo tentando: depois
  # de um intervalo sem tentativa (silenciada, conta parada), começa de novo.
  ESPERA_POR_DONO = 1.day
  INTERVALO_SEM_TENTAR = 6.hours
  SEM_DONO = 'sem_dono'.freeze

  SEM_NUMERO = 'não traz o número pedido; confira a rota, os parâmetros e o campo'.freeze

  # A leitura da vigia não trouxe o número dela. `SemAcesso`: a pessoa não abre o item que a vigia acompanha (a tarefa de
  # outra, por exemplo). Leitura sem item não entra: recurso desligado na conta também dá 404, e pode voltar.
  class SemMedida < StandardError; end
  SemAcesso = Class.new(SemMedida)
  CODIGOS_SEM_ACESSO = %w[401 403 404].freeze

  ESCALAR = { 'type' => %w[string integer number boolean null] }.freeze

  LEITURA = {
    'type' => 'object', 'additionalProperties' => false, 'required' => %w[rota medida],
    'properties' => {
      'rota' => { 'type' => 'string', 'minLength' => 1,
                  'description' => 'A leitura da conta, igual à de ler_da_conta (ex.: "inboxes", "automation_rules").' },
      'parametros' => { 'type' => 'object', 'additionalProperties' => { 'type' => %w[string integer] },
                        'description' => 'Os parâmetros da leitura, como em ler_da_conta (o id do caminho e os filtros).' },
      'medida' => {
        'type' => 'object', 'additionalProperties' => false, 'required' => %w[tipo],
        'description' => 'O número tirado da leitura.',
        'properties' => {
          'tipo' => { 'enum' => MEDIDAS,
                      'description' => 'contagem: quantos itens; soma e maior: de um campo numérico dos itens; ' \
                                       'valor: um número da resposta.' },
          'campo' => { 'type' => 'string', 'minLength' => 1,
                       'description' => 'O campo numérico, com ponto para descer (ex.: "disparos.ultimas_24h"). ' \
                                        'Obrigatório em soma, maior e valor.' },
          'onde' => { 'type' => 'object', 'additionalProperties' => ESCALAR,
                      'description' => 'Só os itens com estes valores (ex.: {"reauthorization_required": true}).' }
        },
        'if' => { 'properties' => { 'tipo' => { 'enum' => %w[soma maior valor] } } },
        'then' => { 'required' => %w[campo] }
      }
    }
  }.freeze

  GATILHO = {
    'type' => 'object', 'additionalProperties' => false,
    'description' => 'Avisa quando TODAS as condições dadas valem. Dê pelo menos uma.',
    'anyOf' => [{ 'required' => %w[acima_de] }, { 'required' => %w[abaixo_de] }, { 'required' => %w[vezes_a_media] }],
    'properties' => {
      'acima_de' => { 'type' => 'number', 'description' => 'Avisa quando a medida passa deste número.' },
      'abaixo_de' => { 'type' => 'number', 'description' => 'Avisa quando a medida fica abaixo deste número.' },
      'vezes_a_media' => { 'type' => 'number', 'minimum' => 1.5,
                           'description' => 'Avisa quando a medida passa N vezes a média da última semana. ' \
                                            'Só vale com 3 dias de medições.' },
      'janela_horas' => { 'type' => 'integer', 'minimum' => 1, 'maximum' => 168,
                          'description' => 'Avisa no máximo uma vez a cada tantas horas. Padrão: 24.' }
    }
  }.freeze

  PARA_QUEM = {
    'type' => 'array', 'maxItems' => 50, 'items' => { 'type' => 'integer' },
    'description' => 'Os administradores que recebem o aviso (ids). Vazio: todos os administradores.'
  }.freeze

  belongs_to :account
  belongs_to :criado_por, class_name: 'User', optional: true

  validates :nome, presence: true, length: { maximum: 120 }
  validates :origem, inclusion: { in: ORIGENS }
  validates :gravidade, inclusion: { in: GRAVIDADES }
  validates :leitura, json_schema: { schema: LEITURA }
  validates :gatilho, json_schema: { schema: GATILHO }
  validates :para_quem, json_schema: { schema: PARA_QUEM }
  validate :rota_da_conta
  validate :cabe_no_teto, on: :create

  scope :da_conta, ->(account) { where(account: account) }
  scope :medindo, -> { where(ativa: true).where('silenciada_ate IS NULL OR silenciada_ate <= ?', Time.current) }

  # A vigia padrão "Conexão caída" como nós a plantamos (#4130): cada canal avisa por si, com o nome da caixa
  # (`ConexaoCaida`). A que a pessoa pediu ou mudou continua medida pelo `Pulso`, do jeito dela.
  def da_conexao?
    padrao = ::Autonomia::Guide::VigiasPadrao.da_conexao
    origem == 'padrao' && leitura == padrao['leitura'] && gatilho == padrao['gatilho']
  end

  def medida = leitura.fetch('medida', {})
  def janela_horas = gatilho.fetch('janela_horas', JANELA_PADRAO_HORAS)

  # A janela em que um momento cai: a mesma vigia avisa no máximo uma vez por janela.
  def janela(momento = Time.current)
    (momento.to_i / janela_horas.hours.to_i).to_s
  end

  # O número da vigia agora (`Medida::Resultado`), com a permissão de quem a criou. Levanta `SemMedida` quando não sai um.
  def medir_agora
    ::Autonomia::Guide::Medida.new(medida).de(ler_agora) || raise(SemMedida, 'sem a medida')
  end

  # Antes de gravar (#4081): vigia de um campo que não existe ficaria ligada e calada para sempre, e a pessoa contando com
  # ela. O número que ainda não apareceu não impede.
  def medivel?
    raise SemMedida, 'sem o campo' unless ::Autonomia::Guide::Medida.new(medida).cabe_em?(ler_agora)

    true
  rescue SemMedida
    errors.add(:leitura, SEM_NUMERO)
    false
  end

  # Este administrador abre o que a vigia acompanha? `:sim`, `:nao` ou `:falhou`, quando a leitura não respondeu e ainda não
  # dá para saber. Só o item pode ser de uma pessoa só; o resto da conta todo administrador lê.
  def aberta_por(user)
    return :sim unless de_um_item?

    ler_agora(user)
    :sim
  rescue SemAcesso
    :nao
  rescue SemMedida
    :falhou
  end

  def esperou_demais_por_dono?(agora = Time.current)
    falhando_desde(agora) <= agora - ESPERA_POR_DONO
  end

  # Os ids de quem recebe o aviso. Quando ninguém da `para_quem` é mais administrador, recebe o dono: sem isso, a vigia
  # mediria sem avisar ninguém.
  def quem_recebe(administradores)
    return administradores if para_quem.empty?

    (para_quem & administradores).presence || [criado_por_id]
  end

  def media = linha_de_base['media']&.to_f

  def historico_suficiente?(agora = Time.current)
    desde = linha_de_base['desde']
    desde.present? && Time.zone.parse(desde) <= agora - HISTORICO_MINIMO
  end

  # O valor cruza o gatilho? Todas as condições dadas têm de valer. A média é a de antes desta medição.
  def cruzou?(valor, agora = Time.current)
    condicoes = []
    condicoes << (valor > gatilho['acima_de']) if gatilho.key?('acima_de')
    condicoes << (valor < gatilho['abaixo_de']) if gatilho.key?('abaixo_de')
    if gatilho.key?('vezes_a_media')
      return false unless historico_suficiente?(agora)

      condicoes << (valor > media.to_f * gatilho['vezes_a_media'])
    end
    condicoes.any? && condicoes.all?
  end

  # O que o pulso grava na vigia não é mudança de configuração: vai direto, sem validar de novo a
  # leitura (uma rota que sumiu não pode travar o pulso) e sem passar pelo caderno do desfazer.
  # rubocop:disable Rails/SkipsModelValidations

  # Soma a medição à média da última semana.
  def medir!(valor, agora = Time.current)
    amostras = [linha_de_base['amostras'].to_i, AMOSTRAS_NA_MEDIA - 1].min
    nova_media = ((media.to_f * amostras) + valor) / (amostras + 1)
    update_columns(linha_de_base: { 'desde' => linha_de_base['desde'] || agora.iso8601, 'amostras' => amostras + 1,
                                    'media' => nova_media.round(4) })
  end

  # Avisou nesta janela: até ela acabar, a vigia não avisa de novo.
  def avisou!(agora = Time.current)
    update_columns(ultima_janela: janela(agora))
  end

  def passar_para!(user_id, agora = Time.current)
    update_columns(criado_por_id: user_id, linha_de_base: linha_de_base.except(SEM_DONO), updated_at: agora)
  end

  def desligar!(agora = Time.current)
    update_columns(ativa: false, linha_de_base: linha_de_base.except(SEM_DONO), updated_at: agora)
  end

  # A leitura falhou na hora da troca: fica para o próximo pulso.
  def esperar_dono!(agora = Time.current)
    falhas = { 'desde' => falhando_desde(agora).iso8601, 'ultima' => agora.iso8601 }
    update_columns(linha_de_base: linha_de_base.merge(SEM_DONO => falhas))
  end
  # rubocop:enable Rails/SkipsModelValidations

  def para_tela
    { 'id' => id, 'nome' => nome, 'origem' => origem, 'leitura' => leitura, 'gatilho' => gatilho, 'para_quem' => para_quem,
      'gravidade' => gravidade, 'ativa' => ativa, 'silenciada_ate' => silenciada_ate&.iso8601, 'criado_por_id' => criado_por_id,
      'media' => media, 'medindo_desde' => linha_de_base['desde'], 'criada_em' => created_at&.iso8601 }
  end

  private

  def de_um_item? = leitura['rota'].include?(':')

  def falhando_desde(agora)
    desde, ultima = linha_de_base.fetch(SEM_DONO, {}).values_at('desde', 'ultima').compact.map { |hora| Time.zone.parse(hora) }
    ultima && ultima >= agora - INTERVALO_SEM_TENTAR ? desde : agora
  end

  def ler_agora(user = criado_por)
    resposta = ::Autonomia::Guide::Consulta.new(account: account, user: user).ler_cru(leitura['rota'], leitura['parametros'] || {})
    raise SemAcesso, "http=#{resposta.codigo}" if de_um_item? && CODIGOS_SEM_ACESSO.include?(resposta.codigo.to_s)
    raise SemMedida, "http=#{resposta.codigo}" unless resposta.codigo.to_s == '200'

    JSON.parse(resposta.corpo)
  rescue ::Autonomia::Guide::Consulta::Recusada, JSON::ParserError => e
    raise SemMedida, e.class.name
  end

  # A leitura tem de ser uma das que o Guia faz na conta (`ler_da_conta`), com parâmetros que ela lê:
  # parâmetro inventado seria ignorado, e a vigia mediria outra coisa sem avisar (#942).
  def rota_da_conta
    rota = leitura.is_a?(Hash) ? leitura['rota'].to_s.strip.delete_prefix('/') : ''
    return if rota.blank?

    consulta = ::Autonomia::Guide::Consulta.new(account: account, user: nil)
    return errors.add(:leitura, "rota #{rota.to_json} não é uma leitura da conta") unless consulta.catalogo.include?(rota)

    parametros = leitura['parametros']
    recusa = consulta.parametros_recusados(rota, parametros) if parametros.is_a?(Hash)
    errors.add(:leitura, recusa) if recusa
  end

  def cabe_no_teto
    return if account.nil? || self.class.da_conta(account).count < TETO_POR_CONTA

    errors.add(:base, "a conta já tem #{TETO_POR_CONTA} vigias; apague ou ajuste uma")
  end
end
