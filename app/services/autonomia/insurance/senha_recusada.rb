# A SENHA DO AGGILIZADOR RECUSADA E A COBRANÇA DA COTAÇÃO (#3807, decisão 13 da #3719): "OK com a senha do Aggilizador
# recusada: cobra quando o agente voltar a cotar."
#
# O aceite (`Autonomia::AceiteDeAgente`) é só de inserção e guarda o `cobra_desde` normal. A data em que a cobrança
# começa de fato é DERIVADA aqui, sem tocar no aceite: `cobra_desde(account, dia)`. Quem lê a data da cobrança da
# Cotação (a faixa, o parar, a Cobrança do mês, a conta no super admin) passa por ela.
#
# O histórico fica na conta, e não na conexão (Desconectar apaga a linha da conexão, e a Cobrança de um mês passado
# precisa dele): `{ 'de' => hora, 'ate' => hora ou nil }` em `accounts.internal_attributes`, do mais antigo para o mais
# novo, no desenho dos bloqueios da Cotação. Só a sincronização da conexão escreve (`acompanhar!`, spec de guarda):
# - abre um período quando o portal recusa a senha da corretora (`failure.cause = credential_rejected`, a mesma que
#   soma `recusas_seguidas`);
# - fecha quando a conexão volta a `ready`: o portal aceitou o login e o agente cota de novo. Com a varredura a seguir,
#   quem fecha é o fim dela (`scan!`): se ela falhar, o agente continua sem cotar e a espera continua.
# A recusa de antes deste histórico é gravada no começo da sincronização (`registrar_antiga!`).
# Outras quedas (portal fora, sessão perdida, causa nossa) não abrem período: a decisão fala só da senha recusada.
module Autonomia::Insurance::SenhaRecusada
  KEY = 'autonomia_insurance_senha_recusada'.freeze

  module_function

  # Chamado pela sincronização com o estado final já gravado, dentro da mesma transação: o período e o status da
  # conexão não divergem. Sem mudança de período, nem trava a conta.
  def acompanhar!(connection)
    account = connection.account
    if cota?(connection)
      gravar!(account) { |periodos| fechado(periodos) } if aberto?(account)
    elsif recusada?(connection) && !aberto?(account)
      gravar!(account) { |periodos| aberto?(account) ? periodos : reaberto(periodos, account) }
    end
  end

  # A senha que cai de novo no mesmo dia em que voltou reabre o período, em vez de somar outro: a cobrança conta dias,
  # e o resultado é o mesmo. Uma recusa que vai e volta não faz a lista crescer a cada sincronização.
  def reaberto(periodos, account)
    ultimo = periodos.last
    volta = ultimo && Time.zone.parse(ultimo['ate'].to_s)
    return periodos + [{ 'de' => Time.current.iso8601, 'ate' => nil }] unless volta && dia_na_conta(volta, account) == hoje(account)

    periodos[0...-1] + [ultimo.merge('ate' => nil)]
  end

  # A conta que já estava com a senha recusada antes deste histórico existir: no começo da sincronização, com o estado
  # de antes dela, o período ganha o começo da queda (`fora_desde`). Sem isso, a primeira recusa nova gravaria "agora",
  # e a senha que volta direto não deixaria período nenhum: a cobrança valeria desde o dia do aceite.
  def registrar_antiga!(connection)
    return unless recusada?(connection) && gravados(connection.account).empty?

    desde = Time.zone.parse(connection.fora_desde.to_s) || Time.current
    gravar!(connection.account) { |periodos| periodos.empty? ? [{ 'de' => desde.iso8601, 'ate' => nil }] : periodos }
  end

  # O agente cota de novo: a conexão está pronta e já foi varrida. A senha salva pela tela sincroniza sem varredura e
  # deixa a varredura para depois (`ScanJob`); numa conexão nunca varrida, quem fecha a espera é o fim dela.
  def cota?(connection)
    connection.ready? && connection.last_capability_scan_at.present?
  end

  # A conexão está fora porque o portal recusou a senha da corretora?
  def recusada?(connection)
    return false unless connection && ::Autonomia::Insurance::Connections::Sync::FORA.include?(connection.status)

    falha = connection.last_failure
    falha.is_a?(Hash) && falha['cause'] == ::Autonomia::Insurance::Connections::Sync::SENHA_RECUSADA
  end

  # -> [[começo, fim], ...] (fim nil no que ainda dura). A conta que já estava com a senha recusada antes deste
  # histórico existir não tem período gravado: vale a conexão de agora, desde o começo da queda (`fora_desde`).
  # `conexao:` a conexão da conta, quando quem chama já a tem (a Cobrança do mês carrega todas de uma vez).
  def periodos(account, conexao: :buscar)
    periodos = gravados(account).filter_map do |periodo|
      comeco = Time.zone.parse(periodo['de'].to_s)
      [comeco, Time.zone.parse(periodo['ate'].to_s)] if comeco
    end
    return periodos if periodos.any? && periodos.last.last.nil?

    conexao = ::Autonomia::Insurance::Connection.find_by(account_id: account.id) if conexao == :buscar
    periodos + Array(aberto_pela_conexao(conexao))
  end

  # -> [[desde, nil]] quando a conexão de agora está com a senha recusada, ou nil.
  def aberto_pela_conexao(conexao)
    [[Time.zone.parse(conexao.fora_desde.to_s) || Time.current, nil]] if recusada?(conexao)
  end

  # -> o primeiro dia cobrado de fato, para um aceite que cobra a partir de `dia` (dia do calendário no fuso da conta),
  # ou nil enquanto a senha segue recusada ("aguardando o agente voltar a cotar"). Um período que começou no dia ou
  # antes e não terminou antes dele leva a cobrança ao dia em que a senha voltou; uma recusa depois que a cobrança
  # começou não muda nada. Os períodos estão em ordem, então a volta que cai noutro período anda de novo.
  # `ate:` a hora em que o aceite foi parado: a volta depois dela não cobra (parou esperando, nada foi cobrado).
  def cobra_desde(account, dia, fuso: ::Autonomia::Agents::Contratados::Gratis.fuso_da_conta(account), conexao: :buscar, ate: nil)
    periodos(account, conexao: conexao).each do |comeco, fim|
      next if comeco.in_time_zone(fuso).to_date > dia
      return nil if fim.nil?

      volta = fim.in_time_zone(fuso).to_date
      next if volta < dia
      # Parado antes de a senha voltar (no mesmo dia, inclusive): nada foi cobrado.
      return nil if ate && fim > ate

      dia = volta
    end
    dia
  end

  def gravados(account)
    Array(account.internal_attributes.to_h[KEY]).map(&:to_h)
  end

  def aberto?(account)
    ultimo = gravados(account).last
    ultimo.present? && ultimo['ate'].nil?
  end

  def fechado(periodos)
    ultimo = periodos.last
    ultimo && ultimo['ate'].nil? ? periodos[0...-1] + [ultimo.merge('ate' => Time.current.iso8601)] : periodos
  end

  # Com a conta travada: outra gravação dos atributos internos ao mesmo tempo não apaga esta. Só a coluna, sem validar
  # a conta nem rodar callbacks: roda dentro da transação da sincronização, e uma conta antiga com outro dado fora do
  # lugar não pode desfazer o status da conexão.
  # Sem mudança (outra sincronização já gravou o mesmo), não escreve.
  def gravar!(account)
    account.with_lock do
      salvo = account.internal_attributes.to_h
      atuais = Array(salvo[KEY]).map(&:to_h)
      novos = sem_os_que_nao_importam(yield(atuais), account)
      account.update_columns(internal_attributes: salvo.merge(KEY => novos)) unless novos == atuais # rubocop:disable Rails/SkipsModelValidations
    end
  end

  # Um período que terminou antes de todo dia de cobrança (o mais antigo dos aceites da Cotação, ou hoje para um aceite
  # que ainda não existe) não muda a data de nenhum: sai da lista. O aberto fica sempre.
  def sem_os_que_nao_importam(periodos, account)
    aceites = ::Autonomia::AceiteDeAgente.where(account_id: account.id, agente: ::Autonomia::PlanoDeAgente::AGENTE_DE_COTACAO)
    limite = [aceites.minimum(:cobra_desde), hoje(account)].compact.min
    periodos.reject do |periodo|
      volta = Time.zone.parse(periodo['ate'].to_s)
      volta && dia_na_conta(volta, account) < limite
    end
  end

  def dia_na_conta(hora, account) = hora.in_time_zone(::Autonomia::Agents::Contratados::Gratis.fuso_da_conta(account)).to_date

  def hoje(account) = dia_na_conta(Time.current, account)
end
