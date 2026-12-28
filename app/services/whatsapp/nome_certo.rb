# #4260 — qual nome o contato deve ter, quando o painel e o WhatsApp dizem nomes diferentes. Troca sozinho quando é seguro;
# na dúvida, o nome fica e o painel mostra o outro com "Usar este nome".
#
# Troca sozinho:
# - pelo nome que a equipe salvou na agenda do celular, uma única vez por contato, se nenhum outro celular da conta conhece
#   a pessoa por outro nome;
# - pelo nome do perfil, se o do painel é só um pedaço dele ou está sem os acentos e as maiúsculas
#   (Whatsapp::PerfilDoContato), e a agenda não diz outra coisa.
# Fica, sem sugestão: o nome que uma pessoa escreveu no painel, o que é mais completo que o do WhatsApp e o que já é igual ao
# da agenda (a equipe já escolheu esse nome).
# Fica, com sugestão: todo o resto. O nome da agenda vem antes do nome do perfil.
#
# `leitura` é o que o celular da conversa sabe (Waha::NomeNaAgenda::Leitura), nil sem celular ou sem resposta. `outras` é um
# bloco com as leituras dos outros celulares, chamado só quando a troca depende delas e lido até o primeiro conflito; nil ou
# false na lista é celular sem resposta, e conta como dúvida. `sem_resposta` diz que a conversa tem celular e ele não
# respondeu: sem saber o que está na agenda, o nome do perfil não completa o do painel.
class Whatsapp::NomeCerto
  def initialize(contato, leitura: nil, sem_resposta: false, outras: -> { [] })
    @contato = contato
    @leitura = leitura
    @sem_resposta = sem_resposta
    @outras = outras
  end

  def aplicar
    if agenda_entra_sozinha?
      # As outras leituras já foram feitas: com o contato travado só se confere de novo o nome dele.
      @contato.with_lock { usar_a_agenda if agenda_entra_sozinha? }
    else
      Whatsapp::PerfilDoContato.acompanhar_nome(@contato, perfil, completar: !agenda_decide? && !@sem_resposta)
    end
  end

  # O nome que o painel oferece, ou nil.
  def sugestao
    nome = candidato
    nome if nome.present? && Whatsapp::ComparaNomes::DIFERENTES.include?(relacao(nome))
  end

  private

  def candidato
    return perfil_novo if Whatsapp::NomeTrocado.escrito?(@contato)
    return agenda if agenda_decide?

    perfil unless Waha::NomeAutomatico.automatico?(perfil, @contato)
  end

  # Quem escreveu o nome já viu o do WhatsApp: só volta a ser sugerido se mudou depois.
  def perfil_novo
    visto = @contato.additional_attributes.to_h[Whatsapp::NomeTrocado::ESCRITO].to_h['perfil']
    perfil if visto.present? && perfil != visto
  end

  # A agenda diz algo que vale: foi escrita pela equipe (ou não há como saber), ou já é igual ao painel.
  def agenda_decide?
    return false if agenda.blank? || agenda == Whatsapp::NomeTrocado.nome_anterior(@contato)

    @leitura.origem != :nosso || relacao(agenda) == :igual
  end

  def agenda_entra_sozinha?
    agenda_decide? && @leitura.origem == :equipe && pode_mudar_pela_agenda? &&
      Whatsapp::ComparaNomes::DIFERENTES.include?(relacao(agenda)) && sem_conflito?
  end

  def pode_mudar_pela_agenda?
    !Whatsapp::NomeTrocado.escrito?(@contato) && !Whatsapp::ComparaNomes.com_numero?(agenda) &&
      !@contato.additional_attributes.to_h[Whatsapp::NomeTrocado::AGENDA_USADA]
  end

  # O nome que nós mesmos gravamos em outro celular não é opinião de ninguém.
  def sem_conflito?
    return @sem_conflito if defined?(@sem_conflito)

    @sem_conflito = @outras.call.all? do |outra|
      outra && (outra.agenda.blank? || outra.origem == :nosso || Whatsapp::ComparaNomes.mesmo?(outra.agenda, agenda))
    end
  end

  def usar_a_agenda
    nome = Whatsapp::PerfilDoContato.limpo(agenda)
    registros = Whatsapp::NomeTrocado.registro(@contato, nome, :agenda).merge(Whatsapp::NomeTrocado::AGENDA_USADA => true)
    registros[Whatsapp::PerfilDoContato::NOME] = perfil if perfil.present?
    Whatsapp::PerfilDoContato.trocar(@contato, nome, registros)
  end

  def relacao(nome)
    Whatsapp::ComparaNomes.relacao(@contato.name, nome)
  end

  def agenda
    @leitura&.agenda
  end

  # Sem o celular, vale o último nome de perfil que o WhatsApp mostrou.
  def perfil
    Whatsapp::PerfilDoContato.limpo(@leitura&.perfil.presence || @contato.additional_attributes.to_h[Whatsapp::PerfilDoContato::NOME])
  end
end
