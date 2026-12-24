# O que o agente vê dos seguros de quem está na conversa (#4148), só para conferir: a mesma resposta de Carteira::ClienteDoNumero, sem
# renovar o prazo da confirmação. E a confirmação que a equipe dá no lugar do cliente (`reconhecer!`).
class Carteira::ComAEquipe::Reconhecido
  def initialize(conversa)
    @account = conversa.account
    @numero = conversa.contact_inbox
    @pessoa = conversa.contact
  end

  # -> relation.
  def seguros
    documento = confirmado&.documento
    da_ficha = Carteira::FichaDoNumero.new(@account, @numero).seguros
    dele = documento ? da_conta.where(dono_documento: documento) : da_conta.none
    da_ficha ? dele.or(da_ficha) : dele
  end

  def atuais = seguros.where(fim_vigencia: Carteira::SegurosParaOAgente.desde(@account)..)

  # Os da ficha que o agente não mostra, porque ninguém sabe se são desta pessoa. O que vale por mais tempo primeiro. -> relation.
  def a_conferir
    na_ficha = da_conta.where(contact_id: @pessoa.id, fim_vigencia: Carteira::SegurosParaOAgente.desde(@account)..)
    Carteira::SoPeloEmail.dos(na_ficha).order(fim_vigencia: :desc, id: :desc)
  end

  def confirmado_depois_de?(quando)
    confirmado&.documento.present? && confirmado.confirmada_em > quando
  end

  # Este número é de quem tem este documento: quem diz é a equipe.
  def reconhecer!(documento)
    guardada = Carteira::Confirmacao.create_or_find_by!(contact_inbox_id: @numero.id) { |nova| nova.account_id = @account.id }
    agora = Time.current
    guardada.with_lock { guardada.update!(documento: documento, confirmada_em: agora, usada_em: agora, erros: 0, errou_em: nil) }
  end

  # O CPF desta pessoa, se alguém já o tem.
  def documento_da_pessoa
    confirmado&.documento || Relacionamentos::Documentos.new(@account).ler(@pessoa)&.valor
  end

  private

  def da_conta = Carteira::Apolice.where(account_id: @account.id)

  def confirmado = Carteira::Confirmacao.find_by(contact_inbox_id: @numero.id)
end
