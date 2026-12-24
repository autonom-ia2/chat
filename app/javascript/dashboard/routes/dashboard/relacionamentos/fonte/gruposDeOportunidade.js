// #4144 — as oportunidades da carteira de seguros: poucos grupos prontos de
// quem já tem um seguro com a corretora e ainda não tem outro que faz sentido.
// Os ids e a ordem são os do servidor (Carteira::Oportunidades): é ele quem diz
// quem pertence a cada um e quantas pessoas são. Na lista de Pessoas a
// oportunidade só aparece enquanto está escolhida (`?grupo=<id>`): quem leva
// até ela são os cartões da aba Seguros. `falta`: o tipo do seguro que a
// pessoa (ou a empresa dela) não tem.
const definir = (id, falta) => {
  const textos = `RELACIONAMENTOS_OPORTUNIDADES.GRUPOS.${id.toUpperCase()}`;
  return {
    id,
    falta,
    nome: `${textos}.NOME`,
    cartao: `${textos}.CARTAO`,
    frase: `${textos}.FRASE`,
  };
};

export const OPORTUNIDADES = [
  definir('auto_sem_residencial', 'residencial'),
  definir('residencial_sem_auto', 'auto'),
  definir('auto_e_residencial_sem_vida', 'vida'),
  definir('empresa_auto_sem_empresarial', 'empresarial'),
  definir('empresarial_sem_vida', 'vida'),
];

// O próximo passo quando ninguém do grupo pode receber campanha.
export const apoioSemCampanha = podeCards =>
  podeCards
    ? 'RELACIONAMENTOS_OPORTUNIDADES.ACOES.NINGUEM_RECEBE_COM_CARDS'
    : 'RELACIONAMENTOS_OPORTUNIDADES.ACOES.NINGUEM_RECEBE';

// A oportunidade com esse id, ou null (o endereço pode trazer qualquer coisa).
export const oportunidadeDe = id =>
  OPORTUNIDADES.find(item => item.id === id) ?? null;

// O que vira cartão na aba Seguros: [{ id, pessoas }] do servidor, só com gente e
// só as que esta tela conhece.
export const oportunidadesComGente = (oportunidades = []) =>
  oportunidades.filter(({ id, pessoas }) => oportunidadeDe(id) && pessoas > 0);

// "1.214 clientes têm auto e não têm residencial com você." (`t` e o idioma do
// painel vêm de quem mostra).
export const fraseDaOportunidade = ({ t, idioma, oportunidade, pessoas }) =>
  t(oportunidade.frase, { quantas: pessoas.toLocaleString(idioma) }, pessoas);
