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
# #4260: o nome que uma pessoa escreveu no painel (Whatsapp::NomeTrocado::ESCRITO) fica mesmo que seja igual ao registro.
# Com `completar`, o nome antigo que é só um pedaço do perfil, ou está sem os acentos e as maiúsculas, também dá lugar a ele
# (Whatsapp::ComparaNomes). Toda troca guarda o nome anterior, para o "Desfazer" do painel.
#
# Foto. Troca sempre que o WhatsApp mostra uma foto diferente (`FOTO`: resumo do endereço da foto sem os parâmetros, que
# expiram e mudam a cada consulta). Sem foto no WhatsApp (tirada ou escondida pela privacidade), sai a foto que veio do
# WhatsApp: a anexada pelo Whatsapp::FotoDoPerfilJob, cujo anexo fica em `ANEXO`. Outra foto (subida por pessoa, ou de antes
# desta regra) fica.
#
# Os registros são gravados direto na coluna, com merge no banco: não disparam o "contato atualizado" (webhook, tela) a cada
# mensagem e não apagam outro atributo gravado ao mesmo tempo.
module Whatsapp::PerfilDoContato
  NOME = 'nome_no_whatsapp'.freeze
  FOTO = 'foto_no_whatsapp'.freeze
  ANEXO = 'foto_no_whatsapp_anexo'.freeze
  # Gravado pelo Avatar::AvatarFromUrlJob: sai com a foto, para o mesmo endereço poder ser baixado de novo.
  RESUMO_DA_URL = 'avatar_url_hash'.freeze

  module_function

  # O nome de perfil que o WhatsApp mostra agora. `automatico`: bloco de quem chama que diz se o nome atual é automático (a
  # Cloud compara com os formatos de telefone dela); é chamado de novo com o contato travado e recarregado.
  def acompanhar_nome(contato, perfil, automatico: -> { false }, completar: false)
    perfil = limpo(perfil)
    return if perfil.blank? || Waha::NomeAutomatico.automatico?(perfil, contato)

    troca = -> { do_whatsapp?(contato, perfil, automatico) || (completar && completa?(contato, perfil)) }
    return unless mudanca?(contato, perfil, troca)

    # Conferido de novo com o contato travado: o nome que uma pessoa acabou de escrever fica.
    contato.with_lock { gravar_nome(contato, perfil, troca.call) }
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

  # Depois de anexar: qual foto é e qual anexo a guarda.
  def registrar_foto(contato, url)
    gravar_atributos(contato, FOTO => resumo(url), ANEXO => contato.avatar.attachment.id)
  end

  # A foto anexada é a que a busca do WhatsApp pôs.
  def foto_do_whatsapp?(contato)
    contato.avatar.attached? && contato.additional_attributes.to_h[ANEXO] == contato.avatar.attachment.id
  end

  # O download não anexou nada: o resumo do endereço sai, para a próxima busca baixar de novo mesmo com o mesmo endereço
  # (o Avatar::AvatarFromUrlJob o grava também quando falha).
  def esquecer_tentativa(contato)
    na_coluna(contato, contato.additional_attributes.to_h.except(RESUMO_DA_URL), "COALESCE(additional_attributes, '{}'::jsonb) - ?",
              RESUMO_DA_URL)
  end

  # O WhatsApp não mostra mais foto: sai a que veio dele.
  def tirar_foto(contato)
    return unless foto_do_whatsapp?(contato)

    contato.avatar.purge
    na_coluna(contato, contato.additional_attributes.to_h.except(FOTO, ANEXO, RESUMO_DA_URL),
              "COALESCE(additional_attributes, '{}'::jsonb) - ? - ? - ?", FOTO, ANEXO, RESUMO_DA_URL)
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
    return true if automatico.call || Waha::NomeAutomatico.automatico?(atual, contato)
    return false if Whatsapp::NomeTrocado.escrito?(contato)

    atual == registro || (registro.nil? && atual == perfil)
  end

  def mudanca?(contato, perfil, troca)
    contato.additional_attributes.to_h[NOME] != perfil || (contato.name != perfil && troca.call)
  end

  # O nome que já veio da agenda de um celular foi escolha da equipe: o perfil não entra por cima dele.
  def completa?(contato, perfil)
    return false if Whatsapp::NomeTrocado.escrito?(contato) || contato.additional_attributes.to_h[Whatsapp::NomeTrocado::AGENDA_USADA]

    !Whatsapp::ComparaNomes.com_numero?(perfil) &&
      %i[pedaco mal_escrito].include?(Whatsapp::ComparaNomes.relacao(contato.name, perfil))
  end

  def gravar_nome(contato, perfil, troca)
    return trocar(contato, contato.name, NOME => perfil) if !troca || contato.name == perfil

    trocar(contato, perfil, Whatsapp::NomeTrocado.registro(contato, perfil, :perfil).merge(NOME => perfil))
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
end
