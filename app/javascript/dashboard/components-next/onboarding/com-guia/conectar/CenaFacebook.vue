<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import { telefoneNoTexto } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import TituloDaCena from '../TituloDaCena.vue';
import AcaoDaCena from './AcaoDaCena.vue';
import EsperaDaCena from './EsperaDaCena.vue';
import FiguraDoSite from './FiguraDoSite.vue';
import LinkDaCena from './LinkDaCena.vue';
import PedirAoSuporte from './PedirAoSuporte.vue';

// O WhatsApp oficial pelo Facebook. `facebook` é o que useConectarPeloFacebook
// devolve; aqui fica só o que a pessoa vê em cada momento.
const props = defineProps({
  facebook: { type: Object, required: true },
  noCelular: { type: Boolean, default: false },
  // Para onde ela volta: o QR Code, o código ou o número.
  voltar: { type: String, required: true },
  // O canal que já existe e só falta terminar o cadastro na Meta.
  cadastro: { type: Object, default: null },
});
const emit = defineEmits(['voltar', 'dados', 'fala']);
// O Facebook pediu para apagar o WhatsApp do celular.
const apagar = defineModel('apagar', { type: Boolean, default: false });

const { t } = useI18n();
const texto = (chave, dados) =>
  t(`ONBOARDING_TRAIL.COM_GUIA.CONECTAR.${chave}`, dados || {});

const { estado, numeroRepetido, canalDoNumero, naoVeAJanela } = props.facebook;

const CENAS = {
  janela: 'JANELA',
  conectando: 'LIGANDO',
  conferindo: 'CONFERINDO',
  fechou: 'FECHOU',
  falhou: 'ERRADO',
  'nao-terminou': 'DEMORA',
  'nao-confirmou': 'DEMORA',
  repetido: 'EM_USO',
};
const cena = computed(() => {
  if (apagar.value) return 'APAGAR';
  // O número já é um canal desta conta: segue com ele, sem avisar.
  if (estado.value === 'repetido' && canalDoNumero.value) return 'LIGANDO';
  return CENAS[estado.value] || (props.cadastro ? 'CADASTRO' : 'INICIO');
});
const esperando = computed(() =>
  ['JANELA', 'LIGANDO', 'CONFERINDO'].includes(cena.value)
);

// A janela que não abre duas vezes seguidas costuma ser bloqueio do navegador.
const vezesQueFechou = ref(0);
watch(estado, agora => {
  if (agora === 'fechou') vezesQueFechou.value += 1;
});

const oficial = (chave, dados) => texto(`OFICIAL.${chave}`, dados);
const titulo = computed(() =>
  cena.value === 'EM_USO'
    ? texto('EM_USO.TITULO', {
        numero: telefoneNoTexto(numeroRepetido.value)
          .replaceAll(' ', '\u00a0')
          .replaceAll('-', '\u2011'),
      })
    : oficial(`${cena.value}.TITULO`)
);
const apoio = computed(() => {
  if (cena.value === 'EM_USO') return texto('EM_USO.OUTRA_CONTA');
  if (cena.value === 'FECHOU' && vezesQueFechou.value > 1)
    return oficial('FECHOU.TEXTO_DE_NOVO');
  return oficial(`${cena.value}.TEXTO`);
});
const fala = computed(() => {
  if (cena.value === 'EM_USO') return texto('EM_USO.FALA');
  if (cena.value === 'APAGAR' && props.noCelular)
    return oficial('APAGAR.FALA_CELULAR');
  if (cena.value === 'FECHOU' && vezesQueFechou.value > 1)
    return oficial(
      props.noCelular ? 'FECHOU.FALA_DE_NOVO_CELULAR' : 'FECHOU.FALA_DE_NOVO'
    );
  // O canal já existe: o que falta é o cadastro, e não o número entrar.
  if (cena.value === 'DEMORA' && props.cadastro)
    return oficial('CADASTRO.FALA');
  return oficial(`${cena.value}.FALA`);
});
watch(fala, agora => emit('fala', agora), { immediate: true });

// Terminou o cadastro no Facebook e o canal continua pedindo.
const tentouOCadastro = ref(false);
const abrir = () => {
  apagar.value = false;
  if (props.cadastro) tentouOCadastro.value = true;
  if (estado.value === 'janela') props.facebook.abrirAJanelaDeNovo();
  else props.facebook.conectar(props.cadastro?.id);
};
</script>

<template>
  <div>
    <TituloDaCena>{{ titulo }}</TituloDaCena>

    <template v-if="cena === 'INICIO'">
      <div
        class="mt-6 grid gap-6 md:mt-8 md:grid-cols-[20rem_1fr] md:items-center md:gap-8 md:baixa:mt-4"
      >
        <FiguraDoSite
          class="max-md:baixa:hidden"
          :endereco="oficial('INICIO.ENDERECO')"
          :botao="oficial('INICIO.NUMERO')"
          :descricao="oficial('INICIO.FIGURA')"
        />
        <div>
          <p class="mb-0 text-base text-n-slate-12">{{ apoio }}</p>
          <AcaoDaCena>
            <Button
              lg
              class="!rounded-xl font-semibold"
              icon="i-ri-facebook-circle-fill"
              :label="oficial('INICIO.BOTAO')"
              @click="abrir"
            />
          </AcaoDaCena>
        </div>
      </div>
      <p class="mb-0 mt-3 flex flex-wrap gap-x-6">
        <LinkDaCena :rotulo="voltar" @click="emit('voltar')" />
        <LinkDaCena :rotulo="oficial('OUTRO_JEITO')" @click="emit('dados')" />
      </p>
    </template>

    <template v-else-if="esperando">
      <EsperaDaCena class="mt-2" :texto="apoio" />
      <!-- O socorro só aparece depois de uma espera, sem empurrar a cena. -->
      <p v-if="cena === 'JANELA'" class="mb-0 mt-3 flex flex-col items-start">
        <LinkDaCena :rotulo="voltar" @click="emit('voltar')" />
        <LinkDaCena
          :class="{ invisible: !naoVeAJanela }"
          :rotulo="oficial('JANELA.NAO_VEJO')"
          @click="abrir"
        />
        <LinkDaCena
          :class="{ invisible: !naoVeAJanela }"
          :rotulo="oficial('JANELA.PEDIU_PARA_APAGAR')"
          @click="apagar = true"
        />
      </p>
    </template>

    <template v-else>
      <p class="mb-0 mt-2 max-w-[40rem] text-base text-n-slate-11">
        {{ apoio }}
      </p>
      <AcaoDaCena>
        <Button
          v-if="cena === 'APAGAR'"
          lg
          class="!rounded-xl font-semibold"
          icon="i-lucide-arrow-right"
          trailing-icon
          :label="oficial(noCelular ? 'APAGAR.BOTAO_CELULAR' : 'APAGAR.BOTAO')"
          @click="emit('voltar')"
        />
        <Button
          v-else
          lg
          class="!rounded-xl font-semibold"
          icon="i-ri-facebook-circle-fill"
          :label="
            cena === 'EM_USO' ? texto('EM_USO.BOTAO') : oficial(`${cena}.BOTAO`)
          "
          @click="abrir"
        />
      </AcaoDaCena>
      <div class="mt-3 flex flex-wrap gap-x-6">
        <LinkDaCena
          v-if="cena === 'APAGAR'"
          :rotulo="oficial('APAGAR.OUTRO')"
          @click="abrir"
        />
        <LinkDaCena v-else :rotulo="voltar" @click="emit('voltar')" />
        <PedirAoSuporte
          v-if="cena === 'EM_USO'"
          oficial
          motivo="NUMERO_EM_OUTRO_CANAL"
          :rotulo="texto('EM_USO.SUPORTE')"
          :numero="numeroRepetido"
        />
        <PedirAoSuporte
          v-else-if="cena === 'DEMORA'"
          oficial
          :motivo="
            estado === 'nao-terminou'
              ? 'NAO_TERMINOU_AQUI'
              : 'FACEBOOK_NAO_CONFIRMOU'
          "
          :rotulo="oficial('DEMORA.SUPORTE')"
          :caixa="cadastro"
        />
        <PedirAoSuporte
          v-else-if="cena === 'CADASTRO' && tentouOCadastro"
          oficial
          motivo="CADASTRO_NAO_FIRMOU"
          :rotulo="oficial('DEMORA.SUPORTE')"
          :caixa="cadastro"
        />
      </div>
    </template>
  </div>
</template>
