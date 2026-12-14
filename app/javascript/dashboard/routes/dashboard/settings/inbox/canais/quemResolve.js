// "Ana Souza ou Bruno Lima": os administradores da conta (menos quem olha), a quem pedir o que só eles resolvem. Até
// três nomes; passando disso, "Ana, Bruno ou Carla ou mais 2". Sem administrador com nome, ''.
// Usado pelo topo da tela do canal e, desde o #3794, pela lista de canais, para as duas dizerem o mesmo nome.
export const quemResolve = ({ agentes, eu, idioma, t }) => {
  const nomes = (agentes || [])
    .filter(agente => agente.role === 'administrator' && agente.id !== eu)
    .map(agente => agente.available_name || agente.name)
    .filter(Boolean);
  if (!nomes.length) return '';
  const lista = new Intl.ListFormat(idioma, { type: 'disjunction' });
  if (nomes.length <= 3) return lista.format(nomes);
  return t('CANAIS_DE_ATENDIMENTO.CANAL.SO_VER.E_MAIS', {
    nomes: lista.format(nomes.slice(0, 3)),
    mais: nomes.length - 3,
  });
};
