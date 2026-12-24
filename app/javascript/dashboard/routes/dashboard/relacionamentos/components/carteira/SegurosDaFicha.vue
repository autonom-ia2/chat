<script setup>
import { onMounted, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { carteiraFonte } from '../../fonte/carteiraFonte';
import { pecaPedida } from '../../fonte/modoCarteira';
import { destinoDoCard } from '../../carteira/cardNoCrm';
import { useApoliceNaUrl } from '../../carteira/useApoliceNaUrl';
import {
  ESTADOS_DOS_SEGUROS as ESTADOS,
  useSegurosDe,
} from '../../carteira/useSegurosDe';
import { leituraDePdf } from '../../carteira/leituraDePdf';
import { useVerPdf } from '../../carteira/useVerPdf';
import DialogoAnexarPdf from './DialogoAnexarPdf.vue';
import EntradaDeFora from './EntradaDeFora.vue';
import GavetaDoSeguro from './GavetaDoSeguro.vue';
import MandarSeguros from '../meusSeguros/MandarSeguros.vue';
import SecaoSeguros from './SecaoSeguros.vue';

// #2897 — os seguros dentro de uma ficha (pessoa ou empresa): o bloco, a gaveta
// do seguro (o endereço ganha `?apolice=<id>`) e o diálogo de guardar o PDF
// direto da linha. A ficha só põe esta peça no lugar; ela mesma fala com a
// fonte da carteira. `demo` é o estado da demonstração que a ficha leu do
// endereço (nulo fora dela). Quem não pode ver os seguros não vê o bloco; quem
// só pode ver a pessoa (`podeEditar` falso) lê e abre o PDF, sem mudar nada.
// #2899 (E6.5) — na ficha da pessoa, quem pode editar, na conta que lê PDF,
// tem embaixo do bloco "Guardar seguro de outra corretora". A ficha da empresa
// não tem: o seguro de fora é sempre da pessoa.
// #4066 — o PDF guardado pela linha que ficou para conferir (é da renovação, ou
// não é deste seguro) abre a gaveta, onde está o aviso.
const props = defineProps({
  donoId: { type: Number, required: true },
  daEmpresa: { type: Boolean, default: false },
  demo: { type: String, default: null },
  podeEditar: { type: Boolean, default: false },
  podeExportar: { type: Boolean, default: false },
  agora: { type: Number, default: () => Date.now() },
  // O nome da pessoa da ficha, para as perguntas do seguro de outra corretora.
  nome: { type: String, default: '' },
});
const emit = defineEmits(['abrirSegurado', 'quantos']);

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const fonte = carteiraFonte({
  demo: props.demo,
  peca: pecaPedida(route.query),
});
const { apolice, abrir, fechar } = useApoliceNaUrl();
// #2898 — "Abrir no CRM" da renovação de um seguro.
const abrirCard = cardId => router.push(destinoDoCard(cardId, fonte.usaDemo));
const verPdfDe = useVerPdf(fonte);
const dialogoDoPdf = useTemplateRef('dialogoDoPdf');
const lePdf = ref(false);

const lista = useSegurosDe(() =>
  props.daEmpresa ? fonte.daEmpresa(props.donoId) : fonte.daPessoa(props.donoId)
);

const verPdf = async seguro => {
  const naoAbriu = await verPdfDe(seguro.id);
  if (!naoAbriu) return;
  useAlert(naoAbriu);
  lista.atualizar();
};
const aoGuardarPdf = ({ seguro }) => {
  lista.atualizar();
  if (seguro.pdfParaConferir) {
    abrir(seguro.id);
    return;
  }
  useAlert(t('RELACIONAMENTOS_CARTEIRA.GAVETA.AVISOS.PDF_GUARDADO'));
};

watch(() => props.donoId, lista.carregar);
// #3071 — quantos seguros a pessoa tem: o "Apagar" da ficha diz que eles saem.
watch(
  () => lista.seguros.value.length,
  quantos => emit('quantos', quantos),
  { immediate: true }
);
onMounted(async () => {
  lista.carregar();
  if (props.podeEditar && !props.daEmpresa) {
    lePdf.value = await leituraDePdf({ demo: fonte.usaDemo, fonte });
  }
});
</script>

<template>
  <SecaoSeguros
    v-if="lista.estado.value !== ESTADOS.ESCONDIDO"
    :seguros="lista.seguros.value"
    :estado="lista.estado.value"
    :da-empresa="daEmpresa"
    :pode-guardar="podeEditar"
    :agora="agora"
    @abrir="abrir($event.id)"
    @pdf="verPdf"
    @guardar="dialogoDoPdf?.abrir($event)"
    @tentar="lista.carregar"
  >
    <template v-if="podeEditar && !daEmpresa" #depois-da-lista>
      <MandarSeguros
        v-if="!fonte.usaDemo && lista.seguros.value.length"
        class="mt-6"
        largo
        :pessoa-id="donoId"
      />
    </template>
    <template v-if="lePdf && podeEditar && !daEmpresa" #rodape>
      <EntradaDeFora
        :pessoa-id="donoId"
        :fonte="fonte"
        :nome="nome"
        @mudou="lista.atualizar"
      />
    </template>
  </SecaoSeguros>
  <GavetaDoSeguro
    :apolice-id="apolice"
    :fonte="fonte"
    :pode-editar="podeEditar"
    :pode-exportar="podeExportar"
    :agora="agora"
    @fechar="fechar"
    @mudou="lista.atualizar"
    @abrir-segurado="emit('abrirSegurado', $event)"
    @abrir-card="abrirCard"
    @abrir-seguro="abrir"
  />
  <DialogoAnexarPdf
    v-if="podeEditar"
    ref="dialogoDoPdf"
    :fonte="fonte"
    @guardado="aoGuardarPdf"
  />
</template>
