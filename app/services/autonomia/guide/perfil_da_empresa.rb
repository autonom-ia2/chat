# O que o Guia sabe da empresa sem ninguém precisar ensinar (#4082): nome, cidade, o que vende.
#
# Cada fato tem uma chave da lista fechada (`Memoria::CHAVES`) e a fonte de onde veio. Quem descobre é código (o primeiro
# acesso, #4087), nunca o modelo. O que a pessoa corrigiu vale mais do que qualquer fonte pública e não é sobrescrito.
class Autonomia::Guide::PerfilDaEmpresa
  MEMORIA = ::Autonomia::Guide::Memoria

  # `autor`: quem estava criando a conta. A tela não mostra o nome dele num fato de fonte pública.
  def initialize(account:, autor:)
    @account = account
    @autor = autor
  end

  # `fonte`: 'cnpj' ou 'site', de onde o código leu; 'pessoa' quando ela respondeu, e aí vale sempre a última resposta.
  # `lido_de`: o CNPJ ou o site consultado. A leitura demora, e a pessoa pode trocar de empresa no meio: o que veio da antiga
  # não entra mais. Por isso o próprio CNPJ (ou site) se grava antes do que foi lido dele, e o site
  # achado pelo CNPJ se grava com `fonte: :cnpj`.
  # `so_atualizar`: para quem confere de novo mais tarde. O fato que a pessoa apagou não volta.
  # -> a `Memoria` gravada, ou nil quando não havia o que gravar (valor vazio, ou a pessoa já corrigiu este fato).
  def gravar(chave, valor, fonte:, lido_de: nil, so_atualizar: false)
    # Sem colchetes: o texto vem de um site, e um "]" fecharia o bloco de dado.
    texto = valor.to_s.delete('[]').squish.truncate(MEMORIA::TAMANHO, separator: ' ')
    return if texto.blank?

    da_pessoa = fonte.to_s == MEMORIA::PESSOA
    MEMORIA.transaction(requires_new: true) do
      escrever(chave.to_s, texto, fonte, da_pessoa: da_pessoa, so_atualizar: so_atualizar) unless da_antiga?(chave.to_s, fonte.to_s, lido_de)
    end
  rescue ActiveRecord::RecordNotUnique
    # Outra gravação do mesmo fato chegou primeiro: a da pessoa entra por cima, a descoberta fica com a que já está lá.
    da_pessoa ? retry : nil
  rescue ActiveRecord::RecordNotFound
    # O administrador acabou de apagar.
    nil
  end

  # "Não é a minha empresa": sai tudo o que veio de fonte pública, inclusive o que a empresa certa não tem. O que a pessoa
  # disse fica. -> quantos saíram.
  def esquecer_publicos = MEMORIA.fatos_da_empresa(@account).where(fonte: MEMORIA::FONTES_PUBLICAS).delete_all

  private

  def escrever(chave, texto, fonte, da_pessoa:, so_atualizar:)
    fato = MEMORIA.fatos_da_empresa(@account).find_or_initialize_by(chave: chave)
    return (salvar(fato, texto, fonte) unless so_atualizar) if fato.new_record?

    # A pessoa pode corrigir enquanto a descoberta ainda roda: confere de novo com a linha travada.
    fato.lock!
    salvar(fato, texto, fonte) if da_pessoa || fato.publico?
  end

  # Com a linha do CNPJ (ou do site) travada: a troca espera esta gravação, ou esta gravação já vê a troca.
  # A linha que sumiu também conta: ela saiu com a empresa antiga, ou alguém a apagou.
  def da_antiga?(chave, fonte, lido_de)
    return false if lido_de.blank? || chave == fonte

    atual = MEMORIA.fatos_da_empresa(@account).lock.find_by(chave: fonte)
    atual.nil? || !atual.mesmo?(lido_de)
  end

  def salvar(fato, texto, fonte)
    conferida_em = Time.current unless fonte.to_s == MEMORIA::PESSOA
    fato.update!(texto: texto, fonte: fonte.to_s, conferida_em: conferida_em, autor_id: @autor.id)
    fato
  end
end
