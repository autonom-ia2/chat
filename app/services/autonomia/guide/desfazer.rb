# Põe a conta de volta como estava antes do Guia agir (#855).
#
# Lê as mudanças da execução de trás para frente: o que o Guia criou é
# apagado, o que ele alterou volta ao valor de antes, o que ele apagou é
# recriado com o mesmo id e os mesmos valores. Tudo numa transação: ou volta
# tudo, ou nada muda.
#
# Conflito não é erro. Se alguém mexeu no mesmo campo depois do Guia, o valor
# dessa pessoa fica — desfazer não pode apagar trabalho de outra pessoa — e o
# relatório diz o que não voltou e por quê. O nome que outro registro já está
# usando também é conflito, não erro (#4085).
#
# O que volta aqui é gravado sem callback. O que a plataforma refaria em outras
# tabelas (o nome da etiqueta nas conversas, a lista de etiquetas da conversa, o
# menu que cada painel guarda) fica com `EfeitosDoDesfazer`, depois da transação.
class Autonomia::Guide::Desfazer
  class Recusado < StandardError; end

  # Mudam sozinhas a cada toque no registro; não contam como "alguém mexeu".
  CARIMBOS = %w[updated_at last_activity_at].freeze
  # Cópia das etiquetas (taggings) na conversa: é refeita a partir delas, nunca comparada nem devolvida.
  COPIAS = { 'conversations' => %w[cached_label_list] }.freeze
  # Dois desfazer cruzados (ou alguém salvando o mesmo registro) podem se travar: o banco derruba um, e ele recomeça.
  TENTATIVAS = 3

  def initialize(execucao:, user:)
    @execucao = execucao
    @user = user
  end

  def perform
    voltar_ou_recomecar
    @efeitos.aplicar
    @relatorio
  end

  private

  def voltar_ou_recomecar
    tentativas ||= 1
    voltar_de_uma_vez
  rescue ActiveRecord::Deadlocked
    raise if (tentativas += 1) > TENTATIVAS

    @execucao.reload
    retry
  end

  # Do zero a cada tentativa: o que a transação derrubada contou não aconteceu.
  def voltar_de_uma_vez
    raise Recusado, I18n.t('autonomia.guide.undo.already_undone') if @execucao.desfeita?
    raise Recusado, I18n.t('autonomia.guide.undo.expired') if @execucao.vencida?

    @relatorio = { 'desfeitas' => 0, 'conflitos' => [] }
    @nao_recriados = Set.new
    @efeitos = ::Autonomia::Guide::EfeitosDoDesfazer.new(@execucao.account, @user)
    ActiveRecord::Base.transaction do
      voltar_tudo(@execucao.mudancas.reorder(ordem: :desc).to_a)
      @execucao.update!(desfeita_em: Time.current, desfeita_por: @user, relatorio_desfazer: @relatorio)
      ::Autonomia::Guide::PassoDoSim.desfeito(@execucao)
    end
  end

  def voltar_tudo(mudancas)
    pausadas = ::Autonomia::Guide::PausadasPeloBloco.new(mudancas)
    mudancas.each { |mudanca| voltar(mudanca) unless pausadas.guardar?(mudanca) }
    pausadas.resolver do |mudanca, nome|
      nome ? conflito(mudanca, ::Autonomia::Guide::PausadasPeloBloco::MOTIVO, nome: nome) : voltou(mudanca)
    end
  end

  def voltar(mudanca)
    case mudanca.operacao
    when 'create' then apagar_criado(mudanca)
    when 'update' then restaurar_alterado(mudanca)
    when 'destroy' then recriar_apagado(mudanca)
    end
  end

  # Apaga pelo próprio model, para os filhos e os efeitos irem junto, como na
  # tela. Já sumiu? Então já está como estava.
  def apagar_criado(mudanca)
    classe = mudanca.record_type.safe_constantize
    return conflito(mudanca, 'unknown_type') if classe.nil?

    registro = classe.unscoped.find_by(classe.primary_key => mudanca.record_id)
    motivo = apagar(registro)
    return conflito(mudanca, motivo) if motivo

    voltou(mudanca)
  end

  def voltou(mudanca)
    @relatorio['desfeitas'] += 1
    @efeitos.anotar(mudanca)
  end

  # O registro que sabe como sair no desfazer responde por si (#2889: a versão da automação é só-leitura e não sai por
  # `destroy!`); devolve o motivo do conflito quando não pode sair. Os outros saem por `destroy!`, como sempre.
  # #3122: com algo de outra pessoa pendurado, não sai — o `destroy!` levaria junto, por exemplo, as conversas do
  # contato. E a recusa do próprio model vira conflito: antes estourava no meio do desfazer, sem resposta para a pessoa.
  def apagar(registro)
    return registro.apagar_ao_desfazer if registro.respond_to?(:apagar_ao_desfazer)
    return 'has_children' if registro && ::Autonomia::Guide::FilhosQueFicam.algum?(registro)

    # Savepoint: se um callback recusa depois do DELETE (o canal da caixa sai em after_destroy), o rollback dele
    # devolve a linha antes do conflito. Sem isso o DELETE parcial ia junto no commit do desfazer.
    ActiveRecord::Base.transaction(requires_new: true) { registro&.destroy! }
    nil
  rescue ActiveRecord::RecordNotDestroyed, ActiveRecord::InvalidForeignKey, ActiveRecord::DeleteRestrictionError
    'not_destroyed'
  end

  def restaurar_alterado(mudanca)
    atual = linha(mudanca)
    return conflito(mudanca, 'missing') if atual.nil?

    # A pessoa já pediu ao Guia para voltar (ou voltou na mão): está como era, não é conflito.
    return voltou(mudanca) if como_era?(mudanca, atual)

    copias = COPIAS.fetch(mudanca.tabela, [])
    mexidos = (mudanca.depois.keys - CARIMBOS - copias).select { |coluna| mexido?(mudanca, coluna, atual) }
    return conflito(mudanca, 'changed_after', mexidos) if mexidos.any?

    recusa = restauracao_recusada(mudanca, atual) || gravar { escrever(mudanca, valores_de_antes(mudanca, atual).except(*copias)) }
    recusa ? conflito(mudanca, recusa) : voltou(mudanca)
  end

  def como_era?(mudanca, atual)
    colunas = mudanca.antes.keys - CARIMBOS - COPIAS.fetch(mudanca.tabela, [])
    antes = valores_de_antes(mudanca, atual)
    colunas.any? && colunas.all? { |coluna| atual[coluna] == antes[coluna] }
  end

  def mexido?(mudanca, coluna, atual)
    return atual[coluna] != mudanca.depois[coluna] unless PorChave.vale?(mudanca.tabela, coluna)

    PorChave.new(mudanca.antes[coluna], mudanca.depois[coluna], atual[coluna]).mexido?
  end

  def valores_de_antes(mudanca, atual)
    mudanca.antes.to_h do |coluna, valor|
      next [coluna, valor] unless PorChave.vale?(mudanca.tabela, coluna)

      [coluna, PorChave.new(valor, mudanca.depois[coluna], atual[coluna]).valor]
    end
  end

  # O índice único do banco recusa quando outro registro já usa o nome (ou o telefone, o endereço); a chave
  # estrangeira, quando aquilo de que ele dependia não existe mais. Os dois são conflito daquele registro, no savepoint
  # dele: o resto do desfazer segue.
  def gravar(&)
    ActiveRecord::Base.transaction(requires_new: true, &)
    nil
  rescue ActiveRecord::RecordNotUnique
    'already_taken'
  rescue ActiveRecord::InvalidForeignKey
    'missing_parent'
  end

  # O model que tem regra para voltar ao estado de antes responde por si (#2889: a automação do motor novo não volta a
  # ficar ligada pelo desfazer; ligar é "assumir e religar", só na tela). Devolve o motivo do conflito, ou nil.
  def restauracao_recusada(mudanca, atual)
    return 'missing_parent' if dono_que_nao_voltou?(mudanca)

    classe = mudanca.record_type.safe_constantize
    classe.recusa_ao_restaurar(mudanca.antes, atual) if classe.respond_to?(:recusa_ao_restaurar)
  end

  def recriar_apagado(mudanca)
    return conflito(mudanca, 'exists') if linha(mudanca)
    return if ja_posta_de_novo?(mudanca)
    return conflito(mudanca, 'changed_after') if arquivo_trocado_depois?(mudanca)

    recusa = dono_que_nao_voltou?(mudanca) ? 'missing_parent' : gravar { inserir(mudanca.tabela, mudanca.antes) }
    return voltou(mudanca) if recusa.nil?

    @nao_recriados << [mudanca.tabela, mudanca.record_id]
    conflito(mudanca, recusa)
  end

  # O filho não aponta de volta para um registro que não voltou: nem todo vínculo tem chave estrangeira no banco para
  # recusar isso.
  def dono_que_nao_voltou?(mudanca)
    return false if @nao_recriados.empty?

    classe = mudanca.record_type.safe_constantize
    classe.present? && classe.reflect_on_all_associations(:belongs_to).any? do |dono|
      tabela = dono.polymorphic? ? mudanca.antes[dono.foreign_type.to_s].to_s.safe_constantize&.table_name : dono.klass.table_name
      @nao_recriados.include?([tabela, mudanca.antes[dono.foreign_key.to_s]])
    end
  end

  # A etiqueta que alguém já pôs de volta: está como estava, e uma segunda linha apareceria repetida.
  def ja_posta_de_novo?(mudanca)
    return false unless mudanca.record_type == ActsAsTaggableOn::Tagging.name

    ActsAsTaggableOn::Tagging.exists?(mudanca.antes.slice('tag_id', 'taggable_type', 'taggable_id', 'context', 'tagger_type', 'tagger_id'))
  end

  # Campo de um arquivo só (foto, logo) em que alguém já pôs outro: fica o dessa pessoa.
  def arquivo_trocado_depois?(mudanca)
    return false unless mudanca.record_type == ActiveStorage::Attachment.name

    campo = mudanca.antes.slice('record_type', 'record_id', 'name')
    anexo = campo['record_type'].safe_constantize&.reflect_on_attachment(campo['name'])
    anexo&.macro == :has_one_attached && ActiveStorage::Attachment.exists?(campo)
  end

  def conflito(mudanca, motivo, colunas = [], nome: nil)
    @relatorio['conflitos'] << { 'tipo' => mudanca.record_type, 'id' => mudanca.record_id,
                                 'passo' => mudanca.passo, 'motivo' => motivo, 'campos' => colunas, 'nome' => nome,
                                 'texto' => texto_do_conflito(motivo, nome) }.compact
  end

  # #2889: o motivo com frase para a pessoa, quando há (autonomia.guide.undo.conflitos.*).
  def texto_do_conflito(motivo, nome)
    I18n.t("autonomia.guide.undo.conflitos.#{motivo}", nome: nome, default: nil)
  end

  def conexao
    ActiveRecord::Base.connection
  end

  def tabela(nome)
    conexao.quote_table_name(nome)
  end

  # A chave é a do model, como o caderno a usou para ler (`Diario#linha`).
  def onde(mudanca)
    chave = mudanca.record_type.safe_constantize&.primary_key || 'id'
    "#{conexao.quote_column_name(chave)} = #{conexao.quote(mudanca.record_id)}"
  end

  # Travada até o fim do desfazer: o que outra pessoa gravar depois desta leitura não é coberto pelo valor de antes.
  def linha(mudanca)
    texto = conexao.select_value("SELECT row_to_json(t) FROM #{tabela(mudanca.tabela)} t WHERE #{onde(mudanca)} " \
                                 "#{::Autonomia::Guide::Diario::TRAVA}")
    texto && JSON.parse(texto)
  end

  # O valor volta pelo próprio Postgres (json_populate_record), coluna a
  # coluna: nada passa pelo tipo do Rails, então campo cifrado volta cifrado.
  def escrever(mudanca, valores)
    return if valores.empty?

    nome = mudanca.tabela
    colunas = valores.keys.map { |coluna| conexao.quote_column_name(coluna) }.join(', ')
    conexao.execute(
      "UPDATE #{tabela(nome)} SET (#{colunas}) = (SELECT #{colunas} FROM " \
      "json_populate_record(NULL::#{tabela(nome)}, #{conexao.quote(valores.to_json)})) " \
      "WHERE #{onde(mudanca)}"
    )
  end

  # Coluna gerada pelo banco não aceita valor: fica de fora e o Postgres a
  # recalcula.
  def inserir(nome, valores)
    gravaveis = conexao.columns(nome).reject(&:virtual?).map(&:name) & valores.keys
    colunas = gravaveis.map { |coluna| conexao.quote_column_name(coluna) }.join(', ')
    conexao.execute(
      "INSERT INTO #{tabela(nome)} (#{colunas}) SELECT #{colunas} FROM " \
      "json_populate_record(NULL::#{tabela(nome)}, #{conexao.quote(valores.to_json)})"
    )
  end
end
