// #4144 — quem entra em cada oportunidade na demonstração. Na conta de verdade
// quem diz é o servidor (Carteira::Oportunidades). Só é carregado no ambiente
// de desenvolvimento, junto da carteira fictícia.
import { aindaTem } from '../carteira/oportunidades';

const daEmpresa = seguro => seguro.segurado?.tipo === 'empresa';
const temDaPessoa = (tem, tipo) =>
  tem.some(item => item.tipo === tipo && !item.deFora && !daEmpresa(item));
const temDaEmpresa = (tem, tipo) =>
  tem.some(item => item.tipo === tipo && !item.deFora && daEmpresa(item));
const naoTem = (tem, tipo) => !tem.some(item => item.tipo === tipo);

const REGRAS = {
  auto_sem_residencial: tem =>
    temDaPessoa(tem, 'auto') && naoTem(tem, 'residencial'),
  residencial_sem_auto: tem =>
    temDaPessoa(tem, 'residencial') && naoTem(tem, 'auto'),
  auto_e_residencial_sem_vida: tem =>
    temDaPessoa(tem, 'auto') &&
    temDaPessoa(tem, 'residencial') &&
    naoTem(tem, 'vida'),
  empresa_auto_sem_empresarial: tem =>
    temDaEmpresa(tem, 'auto') && naoTem(tem, 'empresarial'),
  empresarial_sem_vida: tem =>
    (temDaEmpresa(tem, 'empresarial') || temDaPessoa(tem, 'empresarial')) &&
    naoTem(tem, 'vida'),
};

// { id da oportunidade: (seguros da pessoa) => entra ou não }
export const regrasDasOportunidades = agora =>
  Object.fromEntries(
    Object.entries(REGRAS).map(([id, regra]) => [
      id,
      seguros => regra(seguros.filter(seguro => aindaTem(seguro, agora))),
    ])
  );
