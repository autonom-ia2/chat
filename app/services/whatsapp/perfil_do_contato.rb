# #3677 — nome e foto do contato acompanham o perfil do WhatsApp. Quando o número muda de dono, ou a pessoa troca o nome ou
# a foto no WhatsApp dela, o painel passa a mostrar o perfil atual, sem aviso nem pergunta. Vale para a caixa WAHA
# (Waha::NomeDoContato, Waha::FotoDoContato), a oficial e a híbrida (o nome que vem em cada mensagem da Cloud,
# Whatsapp::IncomingMessageBaseService; a foto da híbrida, WhatsappHybrid::FotoDoContato).
#
# Nome. Só troca o nome que veio do WhatsApp. A origem é guardada por comparação, em `additional_attributes`: `NOME` é o
# último nome de perfil que o WhatsApp mostrou para este contato. O nome atual veio do WhatsApp quando é automático
# (Waha::NomeAutomatico: vazio, telefone, código interno) ou igual a esse registro. Qualquer outro foi escrito por uma pessoa
# (no painel, numa importação, pela API) e nunca é trocado: quem edita o nome já o separa do registro, sem precisar de uma
# marca em cada tela que grava nome.
# Contato de antes desta regra (sem registro): na primeira vez que o perfil aparece, se o nome atual é igual a ele, conta
# como do WhatsApp; se é diferente, não há como saber quem o escreveu, e o nome fica.
#
# Foto. Troca sempre que o WhatsApp mostra uma foto diferente (`FOTO`: resumo do endereço da foto sem os parâmetros, que
# expiram e mudam a cada consulta). Sem foto no WhatsApp (tirada ou escondida pela privacidade), sai a foto que veio do
# WhatsApp; a que uma pessoa subiu no painel depois fica.
#
# Os registros são gravados direto na coluna, com merge no banco: não disparam o "contato atualizado" (webhook, tela) a cada
# mensagem e não apagam outro atributo gravado ao mesmo tempo.
module Whatsapp::PerfilDoContato
  NOME = 'nome_no_whatsapp'.freeze
  FOTO = 'foto_no_whatsapp'.freeze
  # Gravados pelo Avatar::AvatarFromUrlJob.
  SINCRONIZADA_EM = 'last_avatar_sync_at'.freeze
  RESUMO_DA_URL = 'avatar_url_hash'.freeze

  module_function

  # O nome de perfil que o WhatsApp mostra agora. `automatico`: quem chama já sabe que o nome atual é automático (a Cloud
  # compara com os formatos de telefone dela).
  def acompanhar_nome(contato, perfil, automatico: false)
    perfil = limpo(perfil)
    return if perfil.blank? || Waha::NomeAutomatico.automatico?(perfil, contato)
    return unless mudanca?(contato, perfil, automatico)

    contato.with_lock { gravar_nome(contato, perfil, automatico) }
  end

  # Para quem já decidiu o nome (o automático da caixa WAHA, que pode vir da agenda): grava o nome e registra o perfil.
  # Chamar com o contato travado.
  def gravar(contato, nome:, perfil:)
    perfil = limpo(perfil)
    registro = perfil.present? && !Waha::NomeAutomatico.automatico?(perfil, contato) ? { NOME => perfil } : {}
    trocar(contato, nome, registro)
  end

  def mesma_foto?(contato, url)
    contato.avatar.attached? && contato.additional_attributes.to_h[FOTO] == resumo(url)
  end

  def registrar_foto(contato, url)
    gravar_atributos(contato, FOTO => resumo(url))
  end

  # O WhatsApp não mostra mais foto: sai a que veio dele. A que uma pessoa subiu depois da última sincronização fica.
  def tirar_foto(contato)
    return unless contato.avatar.attached? && foto_do_whatsapp?(contato)

    contato.avatar.purge
    na_coluna(contato, contato.additional_attributes.to_h.except(FOTO, RESUMO_DA_URL),
              "COALESCE(additional_attributes, '{}'::jsonb) - ? - ?", FOTO, RESUMO_DA_URL)
  end

  # O endereço da foto sem a consulta: a mesma foto volta com outros parâmetros de validade.
  def resumo(url)
    uri = URI.parse(url.to_s)
    Digest::SHA256.hexdigest("#{uri.host}#{uri.path}")
  rescue URI::InvalidURIError
    Digest::SHA256.hexdigest(url.to_s)
  end

  def limpo(nome)
    nome.to_s.squish.first(ApplicationRecord::MAX_STRING_COLUMN_LENGTH)
  end

  def do_whatsapp?(contato, perfil, automatico)
    atual = contato.name.to_s.squish
    registro = contato.additional_attributes.to_h[NOME]
    automatico || Waha::NomeAutomatico.automatico?(atual, contato) || atual == registro || (registro.nil? && atual == perfil)
  end

  def mudanca?(contato, perfil, automatico)
    contato.additional_attributes.to_h[NOME] != perfil || (do_whatsapp?(contato, perfil, automatico) && contato.name != perfil)
  end

  # Conferido de novo com o contato travado: o nome que uma pessoa acabou de escrever fica.
  def gravar_nome(contato, perfil, automatico)
    nome = do_whatsapp?(contato, perfil, automatico) ? perfil : contato.name
    trocar(contato, nome, NOME => perfil)
  end

  # Nome novo passa pelo update, para a tela, a busca e os webhooks saberem. Contato antigo com outro campo inválido fica com
  # o nome que tinha: a mensagem tem de seguir assim mesmo. O registro sozinho vai direto para a coluna.
  def trocar(contato, nome, registro)
    if nome.present? && nome != contato.name
      atributos = contato.additional_attributes.to_h.merge(registro)
      contato.restore_attributes unless contato.update(name: nome, additional_attributes: atributos)
    elsif registro.any? { |chave, valor| contato.additional_attributes.to_h[chave] != valor }
      gravar_atributos(contato, registro)
    end
  end

  def gravar_atributos(contato, atributos)
    na_coluna(contato, contato.additional_attributes.to_h.merge(atributos), "COALESCE(additional_attributes, '{}'::jsonb) || ?::jsonb",
              atributos.to_json)
  end

  # Grava no banco com a expressão (sobre o valor que está lá) e deixa o objeto em memória igual, sem mudança pendente.
  def na_coluna(contato, em_memoria, expressao, *valores)
    Contact.where(id: contato.id).update_all(["additional_attributes = #{expressao}", *valores]) # rubocop:disable Rails/SkipsModelValidations
    contato.additional_attributes = em_memoria
    contato.clear_attribute_changes([:additional_attributes])
  end

  # A foto anexada não é mais nova que a última sincronização por endereço (a do WhatsApp): ninguém subiu outra no painel.
  def foto_do_whatsapp?(contato)
    sincronizada = contato.additional_attributes.to_h[SINCRONIZADA_EM]
    return false if sincronizada.blank? || contato.additional_attributes.to_h[RESUMO_DA_URL].blank?

    # A sincronização é gravada em segundos inteiros (iso8601), depois de anexar.
    contato.avatar.attachment.created_at.change(usec: 0) <= Time.zone.parse(sincronizada.to_s)
  rescue ArgumentError
    false
  end
end
