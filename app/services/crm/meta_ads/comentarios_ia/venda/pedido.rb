# Vender na conversa (#4010): o "Começar a vender" que o servidor ficou de tentar (ComecarJob), e como ele está. Um por post ou anúncio: o
# pedido novo substitui o anterior. Tocar de novo, parar de vender ou deixar para depois encerra e guarda o texto. O job só age
# enquanto o pedido for o dele, então dois toques nunca valem os dois, e vale sempre o último texto.
#
# Tem fim. `trying`: o servidor está tentando. `failed`: não deu, com o código do motivo (os do "Começar a vender", ou `try_again`), e a tela
# oferece o próximo passo com o texto dela. Tentando há mais de LIMITE (o job se perdeu) também é `failed`. `later`: ela cancelou, e só
# o texto espera por ela.
#
# Fica no Redis, por conta: em Seus posts, por GUARDA ou até alguém ver o motivo na tela (`visto!`); na tela, por TEXTO_FICA depois do último
# pedido da conta. Leva o texto que ela escreveu, para não ter de escrever de novo; nada dele vai ao log.
class Crm::MetaAds::ComentariosIa::Venda::Pedido
  CHAVE = 'crm:venda_na_conversa:pedidos'.freeze
  TENTANDO = 'trying'.freeze
  NAO_DEU = 'failed'.freeze
  PARA_DEPOIS = 'later'.freeze
  DE_NOVO = 'try_again'.freeze
  # As tentativas do ComecarJob cabem em uma hora e meia.
  LIMITE = 2.hours
  GUARDA = 7.days
  TEXTO_FICA = 90.days

  # Os que não deram e ninguém viu, da conta toda: [{ 'kind', 'target_id', 'perfil', 'inbox_id', 'error', 'at', … }], o mais novo primeiro.
  def self.que_nao_deram(account)
    guardados = ::Redis::Alfred.with { |conn| conn.hgetall(chave(account.id)) }.values.map { |json| como_esta(JSON.parse(json)) }
    # O prazo do Redis é o da conta toda e recomeça a cada pedido: o de cada um é conferido aqui.
    guardados.select { |dados| dados['status'] == NAO_DEU && !dados['visto'] && dados['at'] >= GUARDA.ago.to_i }.sort_by { |dados| -dados['at'] }
  end

  def self.como_esta(dados)
    perdido = dados['status'] == TENTANDO && dados['at'] < LIMITE.ago.to_i
    perdido ? dados.merge('status' => NAO_DEU, 'error' => DE_NOVO) : dados
  end

  def self.chave(account_id) = "#{CHAVE}:#{account_id}"

  # alvo: o do Painel ({ 'kind' => 'post', 'perfil', 'post_id' } ou { 'kind' => 'ad', 'ad_id' }).
  def initialize(account, alvo)
    @alvo = alvo.to_h.stringify_keys
    @chave = self.class.chave(account.id)
    @target_id = Crm::MetaAds::ComentariosIa::Painel.target_id_do(@alvo)
    @campo = "#{@alvo['kind']}:#{@target_id}"
  end

  # -> o id que o job leva.
  def abrir!(texto:, inbox_id: nil)
    id = SecureRandom.uuid
    dados = { 'id' => id, 'status' => TENTANDO, 'sells_text' => texto, 'at' => Time.current.to_i, 'kind' => @alvo['kind'],
              'target_id' => @target_id, 'perfil' => @alvo['perfil'], 'inbox_id' => inbox_id }
    trocar { dados }
    id
  end

  # nil sem pedido.
  def atual
    json = ::Redis::Alfred.hget(@chave, @campo)
    self.class.como_esta(JSON.parse(json)) if json
  end

  def vale?(id)
    dados = atual
    dados.present? && dados['id'] == id && dados['status'] == TENTANDO
  end

  # Só o próprio pedido: o job de um que já foi trocado não mexe no novo.
  def nao_deu!(id, motivo)
    trocar { |dados| dados && dados['id'] == id ? dados.merge('status' => NAO_DEU, 'error' => motivo, 'at' => Time.current.to_i) : dados }
  end

  # A tela já disse que não deu, com o texto e o "Tentar de novo": Seus posts não repete.
  def visto!
    trocar { |dados| dados && self.class.como_esta(dados)['status'] == NAO_DEU ? dados.merge('visto' => true) : dados }
  end

  # Sem o id, o job do pedido não acha mais o dele. texto: o do toque novo, para não se perder se ele também falhar. -> se havia um.
  def deixar_para_depois!(texto: nil)
    havia = false
    trocar do |dados|
      havia = dados.present?
      dados&.except('id', 'error', 'visto')&.merge({ 'status' => PARA_DEPOIS, 'sells_text' => texto }.compact)
    end
    havia
  end

  # Já vende como ela pediu. Sem o id (o toque na tela), só o texto guardado: o pedido aberto depois dele continua. -> se havia um.
  def encerrar!(id = nil)
    havia = false
    trocar do |dados|
      havia = dados.present? && (id ? dados['id'] == id : dados['status'] == PARA_DEPOIS)
      havia ? nil : dados
    end
    havia
  end

  private

  # Lê e grava sem ninguém no meio: mudou entre um e outro, lê de novo.
  def trocar(&)
    loop { break if ::Redis::Alfred.with { |conn| conn.watch(@chave) { gravar(conn, &) } } }
  end

  def gravar(conn)
    json = conn.hget(@chave, @campo)
    antes = json && JSON.parse(json)
    depois = yield(antes)
    if depois == antes
      conn.unwatch
      return true
    end

    conn.multi do |transacao|
      depois ? transacao.hset(@chave, @campo, depois.to_json) : transacao.hdel(@chave, @campo)
      transacao.expire(@chave, TEXTO_FICA.to_i)
    end
  end
end
