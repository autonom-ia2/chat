import { computed, readonly, ref, shallowRef } from 'vue';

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
// #4083 — o que esta resposta pede para conferir, um a um: quais a pessoa já abriu.
const vistos = ref([]);
const proximo = computed(() =>
  passos.value?.aConferir.find(({ chave }) => !vistos.value.includes(chave))
);
let telas = [];
let chegando = false;

export const usePassosDoGuia = () => {
  const indoVer = chave => {
    vistos.value = [...vistos.value, chave];
    abertos.value = false;
    chegando = true;
  };

  // `enderecos`: as telas para onde esta resposta leva. `aConferir`: os botões que o servidor escreveu, com o destino
  // (`{ chave, rotulo, alvo }`). `vendo`: a chave da tela que a pessoa tocou.
  const guardar = ({
    texto,
    graficos,
    destaque,
    enderecos,
    aConferir = [],
    vendo,
  }) => {
    if (passos.value?.texto !== texto) vistos.value = [];
    passos.value = { texto, graficos, destaque, aConferir };
    telas = enderecos.map(telaDoEndereco);
    indoVer(vendo);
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
    proximo,
    guardar,
    indoVer,
    tirar,
    mudouDeTela,
    chegou,
  };
};
