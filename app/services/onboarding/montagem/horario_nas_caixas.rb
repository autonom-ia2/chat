# O horário da empresa nas caixas que conectaram (#4087). O Guia sabe o horário antes de haver WhatsApp: quando ele
# conecta, passa a valer nele. A ficha guarda o que o Guia pôs em cada caixa; se ainda estiver igual, ele acompanha a
# correção e a troca de empresa. O horário que a pessoa pôs ou mudou fica com ela.
class Onboarding::Montagem::HorarioNasCaixas
  def initialize(account)
    @account = account
    @ficha = Onboarding::Montagem::Ficha.new(account)
  end

  # Uma vez por caixa: se alguém desligar o horário depois, ele não volta sozinho. Com a conta travada, a correção feita
  # em outra aba no mesmo instante não se perde.
  def conectou(id)
    @account.with_lock do
      caixa = @account.inboxes.find_by(id: id)
      horario = @ficha.proposta.to_h['horario']
      next if caixa.nil? || horario.nil? || @ficha.horarios_das_caixas.key?(caixa.id.to_s)

      ja_tinha = caixa.working_hours_enabled?
      Onboarding::Montagem::Horario.new(horario).na_caixa!(caixa) unless ja_tinha
      @ficha.guardar_horario_da_caixa(caixa.id, ja_tinha ? nil : horario)
    end
  end

  def trocar(horario)
    @ficha.horarios_das_caixas.compact.each do |id, posto|
      caixa = @account.inboxes.find_by(id: id)
      next unless caixa&.working_hours_enabled? && Onboarding::Montagem::Horario.new(posto).igual_ao_da?(caixa)

      Onboarding::Montagem::Horario.new(horario).na_caixa!(caixa)
      @ficha.guardar_horario_da_caixa(id, horario)
    end
  end
end
