// #4144 — o que a pessoa (ou a empresa) da ficha ainda não tem com a corretora.
// Função pura sobre os seguros que a ficha já carregou.
import { SELOS, diasParaTerminar, seloDoSeguro } from '../fonte/selosDoSeguro';

const UM_ANO_EM_DIAS = 365;

// A mesma regra do servidor (Carteira::Oportunidades, TEM): conta o que ainda
// vale. O vencido e o cancelado não contam. O renovado sem a apólice nova
// guardada conta por até um ano depois do fim: a pessoa renovou, só falta o
// registro.
export const aindaTem = (seguro, agora = Date.now()) => {
  const selo = seloDoSeguro(seguro, agora);
  if (selo === SELOS.CANCELADO) return false;
  const dias = diasParaTerminar(seguro, agora);
  if (dias >= 0) return true;
  return (
    selo === SELOS.RENOVADO && !seguro.apoliceNova && dias >= -UM_ANO_EM_DIAS
  );
};

const DA_PESSOA = ['auto', 'residencial', 'vida'];
const DA_EMPRESA = ['auto', 'empresarial', 'vida'];

// Os tipos que faltam, na ordem da tela. O seguro de outra corretora que está
// guardado conta como "tem fora" e não aparece aqui. Sem nenhum seguro na
// ficha não há o que comparar: a lista vem vazia.
export const oQueFalta = (seguros = [], { daEmpresa = false, agora } = {}) => {
  if (!seguros.length) return [];
  const tem = new Set(
    seguros.filter(seguro => aindaTem(seguro, agora)).map(({ tipo }) => tipo)
  );
  return (daEmpresa ? DA_EMPRESA : DA_PESSOA).filter(tipo => !tem.has(tipo));
};
