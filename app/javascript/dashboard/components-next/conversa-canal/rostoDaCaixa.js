// O rosto neutro de uma mensagem sem pessoa conhecida (a mandada pelo celular sem ninguém
// atribuído, #1941): a foto da caixa ou o ícone do canal, pronto para o Avatar.
import { getInboxIconByType, tipoDoIconeDaCaixa } from 'dashboard/helper/inbox';

export const rostoDaCaixa = (caixa, nomeSemFoto) => {
  const { name, avatar_url: foto, medium, voice_enabled: comVoz } = caixa;
  const iconName = foto
    ? null
    : getInboxIconByType(tipoDoIconeDaCaixa(caixa), medium, 'fill', comVoz);
  return {
    name: iconName ? '' : name || nomeSemFoto,
    src: foto || '',
    iconName,
  };
};
