<script setup>
// #4012 — o Instagram recusou as novas, e as de antes continuam lá: a pessoa vê isso e pode tirar. O toque lê o que está no
// ar na hora e mostra quais saem. As recusadas e as versões mais curtas ficam na tela, para ela continuar.
import { nextTick, ref, watch } from 'vue';
import AvisoDaJornada from '../../canais/conectar/AvisoDaJornada.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import ConfirmarTirar from './ConfirmarTirar.vue';
import { FALHA_DE_TIRAR } from './telaDasPerguntas';

const props = defineProps({
  // As que a última leitura encontrou no Instagram; null quando não se sabe.
  perguntas: { type: Array, default: null },
  // () => as que estão lá agora, ou null quando não deu para ver.
  conferir: { type: Function, required: true },
  // (as que a pessoa viu) => a resposta, com as chaves de FALHA_DE_TIRAR.
  tirar: { type: Function, required: true },
});

const raiz = ref(null);
const janela = ref(null);
// 'ver' | 'tirar': o que espera a resposta.
const esperando = ref('');
const falha = ref('');
const saiu = ref(false);
const mudaram = ref(false);

// O botão tocado some: o foco segue para o aviso que ficou no lugar.
const focarOAviso = async () => {
  await nextTick();
  raiz.value
    ?.querySelector('[data-aviso-titulo]')
    ?.focus({ preventScroll: true });
};
const verAgora = async () => {
  esperando.value = 'ver';
  const la = await props.conferir();
  esperando.value = '';
  falha.value = la ? '' : FALHA_DE_TIRAR.nao_vimos;
  mudaram.value = false;
  if (la?.length) {
    janela.value?.open();
    return;
  }
  saiu.value = Boolean(la);
  focarOAviso();
};
const tirarAgora = async () => {
  esperando.value = 'tirar';
  const resultado = await props.tirar(props.perguntas);
  esperando.value = '';
  // São outras: a janela continua, com a lista nova. Sem nenhuma, não há o que tirar.
  mudaram.value = resultado === 'mudaram' && props.perguntas?.length > 0;
  if (mudaram.value) {
    falha.value = '';
    janela.value?.open();
    return;
  }
  janela.value?.close();
  falha.value = FALHA_DE_TIRAR[resultado];
  saiu.value = ['saiu', 'mudaram'].includes(resultado);
  focarOAviso();
};
const tentarDeNovo = () =>
  falha.value === FALHA_DE_TIRAR.nao_vimos ? verAgora() : tirarAgora();
// A tela conseguiu ver sozinha: o aviso já não vale.
watch(
  () => props.perguntas,
  la => {
    if (la && falha.value === FALHA_DE_TIRAR.nao_vimos) falha.value = '';
  }
);
</script>

<template>
  <div ref="raiz" class="contents" data-as-que-continuam>
    <AvisoDaJornada
      v-if="falha"
      icone="i-lucide-circle-alert"
      alerta
      :data-falha="falha"
      :titulo="$t(`INSTAGRAM_PORTAS.PERGUNTAS.${falha}.TITULO`)"
      :texto="$t(`INSTAGRAM_PORTAS.PERGUNTAS.${falha}.TEXTO`)"
    >
      <template #acoes>
        <BotaoDaJornada
          secundario
          icone="i-lucide-refresh-cw"
          :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.TENTAR')"
          :carregando="Boolean(esperando)"
          data-tentar-de-novo
          @click="tentarDeNovo"
        />
      </template>
    </AvisoDaJornada>
    <AvisoDaJornada
      v-else-if="saiu"
      tom="verde"
      data-saiu
      :titulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.AINDA_LA.SAIU')"
      :texto="$t('INSTAGRAM_PORTAS.PERGUNTAS.AINDA_LA.SAIU_APOIO')"
    />
    <AvisoDaJornada
      v-else-if="perguntas?.length"
      tom="azul"
      icone="i-lucide-message-circle"
      data-ainda-la
      :titulo="
        $t('INSTAGRAM_PORTAS.PERGUNTAS.AINDA_LA.TITULO', perguntas.length)
      "
      :texto="$t('INSTAGRAM_PORTAS.PERGUNTAS.AINDA_LA.TEXTO', perguntas.length)"
    >
      <template #acoes>
        <BotaoDaJornada
          secundario
          :rotulo="$t('INSTAGRAM_PORTAS.PERGUNTAS.TIRAR')"
          :carregando="esperando === 'ver'"
          data-tirar
          @click="verAgora"
        />
      </template>
    </AvisoDaJornada>
    <ConfirmarTirar
      ref="janela"
      :perguntas="perguntas || []"
      :tirando="esperando === 'tirar'"
      :mudaram="mudaram"
      @tirar="tirarAgora"
    />
  </div>
</template>
