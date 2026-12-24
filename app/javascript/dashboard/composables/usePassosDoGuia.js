import { readonly, ref, shallowRef } from 'vue';

// A resposta que a pessoa está seguindo no celular (#4084). O Guia leva até a tela
// e sai da frente; os passos continuam a um toque, no pé da tela, enquanto ela
// estiver numa tela que faz parte da resposta.
const DAS_CONVERSAS = [
  'dashboard',
  'conversations',
  'inbox',
  'label',
  'team',
  'custom_view',
  'mentions',
  'unattended',
  'participating',
];
// Nestas partes do painel, a tela é o segundo pedaço do endereço.
const COM_TELAS_DENTRO = ['settings', 'autonomia'];

// A tela do menu a que o endereço pertence: abrir um detalhe, uma aba ou um
// formulário dela não muda de tela. `/app/accounts/1/settings/labels` -> settings/labels
export const telaDoEndereco = endereco => {
  const [tela, dentro] = endereco.split('/').filter(Boolean).slice(3);
  if (DAS_CONVERSAS.includes(tela)) return 'conversas';
  return COM_TELAS_DENTRO.includes(tela) ? `${tela}/${dentro}` : tela;
};

const passos = shallowRef(null);
const abertos = ref(false);
let telas = [];
let chegando = false;

export const usePassosDoGuia = () => {
  // `enderecos`: as telas para onde esta resposta leva.
  const guardar = ({ texto, graficos, destaque, enderecos }) => {
    passos.value = { texto, graficos, destaque };
    abertos.value = false;
    telas = enderecos.map(telaDoEndereco);
    chegando = true;
  };

  const tirar = () => {
    passos.value = null;
    abertos.value = false;
  };

  const mudouDeTela = endereco => {
    if (!passos.value) return;
    const tela = telaDoEndereco(endereco);
    if (!chegando && !telas.includes(tela)) tirar();
  };

  // O endereço pode levar a outro: vale também a tela em que ele parou. Conta até
  // quando a pessoa já estava lá.
  const chegou = endereco => {
    telas.push(telaDoEndereco(endereco));
    chegando = false;
  };

  return {
    passos: readonly(passos),
    abertos,
    guardar,
    tirar,
    mudouDeTela,
    chegou,
  };
};
