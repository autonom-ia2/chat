import { useI18n } from 'vue-i18n';
import { linhasDaSemana, partesDaHora } from './semana';

// O horário escrito como a pessoa fala: "Segunda a sexta", "8h às 18h".
export const useTextoDoHorario = () => {
  const { t } = useI18n();
  const texto = (chave, dados) =>
    t(`ONBOARDING_TRAIL.COM_GUIA.${chave}`, dados || {});

  const textoDosDias = ({ de, ate }) =>
    de === ate
      ? texto(`DIAS.${de}`)
      : texto('LOJA.ENTRE_DIAS', {
          de: texto(`DIAS.${de}`),
          ate: texto(`DIAS_NO_MEIO.${ate}`),
        });

  const hora = valor => {
    const partes = partesDaHora(valor);
    return texto(
      partes.m === '00' ? 'LOJA.HORA' : 'LOJA.HORA_E_MINUTO',
      partes
    );
  };

  const textoDasHoras = ({ fechado, abre, fecha }) =>
    fechado
      ? texto('LOJA.FECHADO')
      : texto('LOJA.ENTRE_HORAS', { abre: hora(abre), fecha: hora(fecha) });

  // Só os dias em que abre: "Segunda a sábado".
  const diasAbertos = dias =>
    linhasDaSemana(
      (dias || []).map(({ dia, fechado }) => ({ dia, fechado: !!fechado }))
    )
      .filter(linha => !linha.fechado)
      .map(textoDosDias)
      .join(', ');

  return { textoDosDias, textoDasHoras, diasAbertos };
};
