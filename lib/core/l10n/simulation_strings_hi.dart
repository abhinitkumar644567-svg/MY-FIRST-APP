/// Clean, natural Hindi titles & descriptions for the 81 Class 12th PhET,
/// interactive visual lab, and derivation entries.
///
/// NOTE: Formulas, exponents/squares, matrices, determinants, units, and URLs
/// are intentionally excluded so toggling Hindi NEVER corrupts math notation.
abstract final class SimulationStringsHi {
  static const String defaultDerivationSubtitle =
      'चरण-दर-चरण व्युत्पत्ति और विज़ुअल लैब';
  static const String defaultMathLabSubtitle =
      'इंटरैक्टिव ग्राफ़िंग और अवधारणा लैब';
  static const String defaultConceptFlowSubtitle =
      'संरचित अवधारणा प्रवाह और विज़ुअल लैब';

  static const Map<String, ({String title, String subtitle})> byId = {
    // ── Physics (34) ──
    'c12_physics_charges_and_fields': (
      title: 'आवेश और विद्युत क्षेत्र (Charges and Fields)',
      subtitle: 'विद्युत क्षेत्र सदिश और समविभव रेखाओं का दृश्य अध्ययन',
    ),
    'c12_physics_coulomb_s_law': (
      title: 'कूलॉम का नियम (Coulomb\'s Law)',
      subtitle: 'आवेश और दूरी के साथ स्थिरवैद्युत बल को समझें',
    ),
    'c12_physics_gauss_s_law_electric_flux': (
      title: 'गॉस का नियम और विद्युत फ्लक्स',
      subtitle: 'बंद पृष्ठों से गुजरने वाले फ्लक्स की इंटरैक्टिव अवधारणा',
    ),
    'c12_physics_capacitor_lab_basics': (
      title: 'संधारित्र लैब: मूल बातें (Capacitor Lab)',
      subtitle: 'प्लेट क्षेत्रफल, दूरी व आवेश बदलकर धारिता जांचें',
    ),
    'c12_physics_circuit_construction_kit_dc_ac': (
      title: 'परिपथ निर्माण किट: DC और AC',
      subtitle: 'लाइव वोल्टेज और धारा के साथ DC व AC परिपथ बनाएं',
    ),
    'c12_physics_ohm_s_law': (
      title: 'ओम का नियम (Ohm\'s Law)',
      subtitle: 'वोल्टेज और प्रतिरोध से विद्युत धारा पर प्रभाव देखें',
    ),
    'c12_physics_faraday_s_electromagnetic_lab': (
      title: 'फैराडे विद्युत-चुंबकीय लैब',
      subtitle: 'कुंडली, चुंबक, ट्रांसफ़ॉर्मर और प्रेरित EMF का प्रयोग',
    ),
    'c12_physics_faraday_s_law': (
      title: 'फैराडे का नियम (Faraday\'s Law)',
      subtitle: 'कुंडली से छड़ चुंबक गुजारकर प्रेरित वोल्टेज देखें',
    ),
    'c12_physics_generator': (
      title: 'जनित्र (Generator)',
      subtitle: 'यांत्रिक घूर्णन को प्रत्यावर्ती EMF में बदलें',
    ),
    'c12_physics_wave_on_a_string': (
      title: 'डोरी पर तरंग (Wave on a String)',
      subtitle: 'आयाम, आवृत्ति, अवमंदन और तनाव समायोजित करें',
    ),
    'c12_physics_bending_light': (
      title: 'प्रकाश का अपवर्तन (Bending Light)',
      subtitle: 'स्नेल का नियम, अपवर्तन और पूर्ण आंतरिक परावर्तन',
    ),
    'c12_physics_geometric_optics': (
      title: 'ज्यामितीय प्रकाशिकी (Geometric Optics)',
      subtitle: 'लेंस और दर्पण में वास्तविक व आभासी प्रतिबिंब देखें',
    ),
    'c12_physics_wave_interference': (
      title: 'तरंग व्यतिकरण (Wave Interference)',
      subtitle: 'द्वि-झिर्री व्यतिकरण, विवर्तन और फ्रिंज चौड़ाई',
    ),
    'c12_physics_photoelectric_effect': (
      title: 'प्रकाश-विद्युत प्रभाव (Photoelectric Effect)',
      subtitle: 'देहली आवृत्ति, निरोधी विभव और फोटॉन ऊर्जा',
    ),
    'c12_physics_models_of_the_hydrogen_atom': (
      title: 'हाइड्रोजन परमाणु के मॉडल',
      subtitle: 'स्पेक्ट्रमी रेखाएं और क्वांटीकृत इलेक्ट्रॉन संक्रमण',
    ),
    'c12_physics_radioactive_dating_game': (
      title: 'रेडियोधर्मी डेटिंग प्रयोग',
      subtitle: 'घातांकी अर्ध-आयु क्षय और कार्बन डेटिंग',
    ),
    'c12_physics_rutherford_scattering': (
      title: 'रदरफोर्ड प्रकीर्णन (Rutherford Scattering)',
      subtitle: 'अल्फ़ा-कण विक्षेपण और नाभिकीय त्रिज्या अवधारणा',
    ),
    'c12_physics_band_structure_semiconductors': (
      title: 'बैंड संरचना और अर्धचालक',
      subtitle: 'संयोजकता/चालन बैंड, डोपिंग और p-n संधि अवधारणा',
    ),
    'c12_physics_electric_field_of_a_dipole_axial_equatoria': (
      title: 'विद्युत द्विध्रुव का क्षेत्र (अक्षीय व निरक्षीय)',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_gauss_s_law_applications': (
      title: 'गॉस के नियम के अनुप्रयोग',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_parallel_plate_capacitor_with_without_diel': (
      title: 'समानांतर प्लेट संधारित्र (परावैद्युत सहित व रहित)',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_wheatstone_bridge_kirchhoff_balance': (
      title: 'व्हीटस्टोन सेतु और किरचॉफ़ संतुलन',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_biot_savart_law_circular_loop_axis': (
      title: 'बायो-सावर्ट नियम (वृत्ताकार लूप अक्ष)',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_ampere_s_circuital_law_solenoid_toroid': (
      title: 'एम्पीयर का परिपथीय नियम (परिनालिका व टोरॉइड)',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_force_between_two_parallel_currents': (
      title: 'दो समानांतर धारावाही चालकों के बीच बल',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_torque_on_a_current_loop': (
      title: 'धारावाही लूप पर बल आघूर्ण',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_self_mutual_inductance_and_induced_emf': (
      title: 'स्व-प्रेरण, अन्योन्य प्रेरण और प्रेरित EMF',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_ac_rlc_phasor_impedance_resonance': (
      title: 'AC RLC फेज़र, प्रतिबाधा और अनुनाद',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_lens_maker_s_formula': (
      title: 'लेंस निर्माता सूत्र (Lens Maker\'s Formula)',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_prism_minimum_deviation_formula': (
      title: 'प्रिज़्म न्यूनतम विचलन सूत्र',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_ydse_fringe_width': (
      title: 'YDSE फ्रिंज चौड़ाई व्युत्पत्ति',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_einstein_photoelectric_equation': (
      title: 'आइंस्टीन प्रकाश-विद्युत समीकरण',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_bohr_radius_energy_levels': (
      title: 'बोहर त्रिज्या और ऊर्जा स्तर',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_physics_radioactive_decay_law': (
      title: 'रेडियोधर्मी क्षय नियम',
      subtitle: defaultDerivationSubtitle,
    ),

    // ── Chemistry (17) ──
    'c12_chemistry_concentration': (
      title: 'सांद्रता (Concentration)',
      subtitle: 'जलीय विलयनों में तनुकरण, मोलरता और संतृप्ति',
    ),
    'c12_chemistry_molarity': (
      title: 'मोलरता (Molarity)',
      subtitle: 'विलेय के मोल और विलयन के आयतन की तुलना',
    ),
    'c12_chemistry_acid_base_solutions': (
      title: 'अम्ल-क्षार विलयन (Acid-Base Solutions)',
      subtitle: 'प्रबल/दुर्बल अम्ल व क्षार की चालकता तुलना',
    ),
    'c12_chemistry_ph_scale': (
      title: 'pH स्केल (pH Scale)',
      subtitle: 'दैनिक विलयनों में pH, [H+] और [OH-] मापें',
    ),
    'c12_chemistry_salts_and_solubility': (
      title: 'लवण और विलेयता (Salts & Solubility)',
      subtitle: 'Ksp साम्यावस्था और आयनिक वियोजन समझें',
    ),
    'c12_chemistry_reversible_reactions': (
      title: 'उत्क्रमणीय अभिक्रियाएँ',
      subtitle: 'सक्रियण ऊर्जा, ताप और गतिक साम्यावस्था',
    ),
    'c12_chemistry_reactions_and_rates': (
      title: 'अभिक्रियाएँ और वेग (Reactions & Rates)',
      subtitle: 'टक्कर सिद्धांत और सक्रियण अवरोध का दृश्य अध्ययन',
    ),
    'c12_chemistry_states_of_matter': (
      title: 'द्रव्य की अवस्थाएँ (States of Matter)',
      subtitle: 'अवस्था परिवर्तन और अणुओं की गतिक चाल',
    ),
    'c12_chemistry_battery_resistor_circuit': (
      title: 'बैटरी-प्रतिरोधक परिपथ',
      subtitle: 'विद्युत रसायन वोल्टेज और इलेक्ट्रॉन प्रवाह सादृश्य',
    ),
    'c12_chemistry_build_a_molecule': (
      title: 'अणु निर्माण (Build a Molecule)',
      subtitle: 'परमाणुओं से सहसंयोजक और आयनिक संरचनाएँ बनाएं',
    ),
    'c12_chemistry_molecule_shapes': (
      title: 'अणु आकृतियाँ (Molecule Shapes)',
      subtitle: 'VSEPR बंध कोण और एकाकी युग्म प्रतिकर्षण',
    ),
    'c12_chemistry_van_t_hoff_factor_colligative_properties': (
      title: 'वान्ट हॉफ गुणांक और अणुसंख्य गुणधर्म',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_chemistry_nernst_equation_gibbs_free_energy': (
      title: 'नेर्न्स्ट समीकरण और गिब्स मुक्त ऊर्जा',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_chemistry_zero_first_order_integrated_rate_laws': (
      title: 'शून्य व प्रथम कोटि समाकलित वेग नियम',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_chemistry_arrhenius_equation_ln_k_vs_1_t': (
      title: 'आर्हेनियस समीकरण (ln k vs 1/T)',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_chemistry_faraday_s_laws_of_electrolysis': (
      title: 'फैराडे के विद्युत अपघटन नियम',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_chemistry_conductance_kohlrausch_relation': (
      title: 'चालकता और कोलराउश संबंध',
      subtitle: defaultDerivationSubtitle,
    ),

    // ── Mathematics (16) ──
    'c12_math_function_relation_mapping_lab': (
      title: 'फलन और संबंध मैपिंग लैब',
      subtitle: defaultMathLabSubtitle,
    ),
    'c12_math_inverse_trig_domain_range_visualizer': (
      title: 'प्रतिलोम त्रिकोणमितीय प्रांत व परिसर विज़ुअलाइज़र',
      subtitle: defaultMathLabSubtitle,
    ),
    'c12_math_matrix_determinant_systems_explorer': (
      title: 'आव्यूह (Matrix) व सारणिक (Determinant) एक्सप्लोरर',
      subtitle: defaultMathLabSubtitle,
    ),
    'c12_math_continuity_differentiability_tangent_lab': (
      title: 'संततता और अवकलनीयता स्पर्शरेखा लैब',
      subtitle: defaultMathLabSubtitle,
    ),
    'c12_math_maxima_minima_rate_of_change_lab': (
      title: 'उच्चिष्ठ, निम्निष्ठ और परिवर्तन दर लैब',
      subtitle: defaultMathLabSubtitle,
    ),
    'c12_math_definite_integral_riemann_area_lab': (
      title: 'निश्चित समाकल रीमन क्षेत्रफल लैब',
      subtitle: defaultMathLabSubtitle,
    ),
    'c12_math_differential_equation_slope_field_lab': (
      title: 'अवकल समीकरण ढाल-क्षेत्र (Slope-Field) लैब',
      subtitle: defaultMathLabSubtitle,
    ),
    'c12_math_3d_vectors_planes_visualizer': (
      title: '3D सदिश और समतल विज़ुअलाइज़र',
      subtitle: defaultMathLabSubtitle,
    ),
    'c12_math_linear_programming_feasible_region_lab': (
      title: 'रैखिक प्रोग्रामन सुसंगत क्षेत्र लैब',
      subtitle: defaultMathLabSubtitle,
    ),
    'c12_math_bayes_theorem_probability_tree': (
      title: 'बेज़ प्रमेय (Bayes\' Theorem) प्रायिकता वृक्ष',
      subtitle: defaultMathLabSubtitle,
    ),
    'c12_math_chain_implicit_parametric_differentiation': (
      title: 'श्रृंखला, अस्पष्ट व प्राचलिक अवकलन',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_math_integration_by_parts_ilate_partial_fractio': (
      title: 'खंडशः समाकलन (ILATE) व आंशिक भिन्न',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_math_fundamental_theorem_of_calculus': (
      title: 'कलन का मूलभूत प्रमेय',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_math_area_between_two_curves': (
      title: 'दो वक्रों के बीच का क्षेत्रफल',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_math_linear_first_order_differential_equation': (
      title: 'प्रथम कोटि रैखिक अवकल समीकरण',
      subtitle: defaultDerivationSubtitle,
    ),
    'c12_math_shortest_distance_between_skew_lines_plane': (
      title: 'विषम रेखाओं की न्यूनतम दूरी और समतल कोण',
      subtitle: defaultDerivationSubtitle,
    ),

    // ── Biology (14) ──
    'c12_biology_natural_selection': (
      title: 'प्राकृतिक चयन (Natural Selection)',
      subtitle: 'पीढ़ियों में उत्परिवर्तन, चयन दबाव और अनुकूलन',
    ),
    'c12_biology_gene_expression_essentials': (
      title: 'जीन अभिव्यक्ति के मूल तत्व',
      subtitle: 'DNA अनुलेखन, mRNA अनुवाद और प्रोटीन निर्माण',
    ),
    'c12_biology_neuron_action_potential': (
      title: 'न्यूरॉन (क्रिया विभव)',
      subtitle: 'आयन चैनल, विध्रुवण और तंत्रिका आवेग संचरण',
    ),
    'c12_biology_membrane_transport_osmosis_lab': (
      title: 'झिल्ली परिवहन और परासरण लैब',
      subtitle: 'कोशिका झिल्ली में विसरण, एक्वापोरिन और परासरणीयता',
    ),
    'c12_biology_mendelian_punnett_dihybrid_lab': (
      title: 'मेंडेलियन पनेट व द्विसंकर लैब',
      subtitle: 'प्रभाविता, पृथक्करण और 9:3:3:1 अनुपात का प्रयोग',
    ),
    'c12_biology_dna_replication_transcription_flow': (
      title: 'DNA प्रतिकृति व अनुलेखन प्रवाह',
      subtitle: 'अग्रगामी/पश्चगामी श्रृंखला और RNA पॉलीमरेज़ पथ',
    ),
    'c12_biology_ecosystem_trophic_population_lab': (
      title: 'पारिस्थितिकी तंत्र पोषी स्तर व जनसंख्या लैब',
      subtitle: '10% ऊर्जा प्रवाह पिरामिड और धारण क्षमता',
    ),
    'c12_biology_biodiversity_species_area_explorer': (
      title: 'जैव-विविधता व प्रजाति-क्षेत्रफल एक्सप्लोरर',
      subtitle: 'log S = log C + Z log A संबंध का अध्ययन',
    ),
    'c12_biology_monohybrid_dihybrid_ratios': (
      title: 'एकसंकर और द्विसंकर अनुपात',
      subtitle: defaultConceptFlowSubtitle,
    ),
    'c12_biology_linkage_recombination_frequency': (
      title: 'सहलग्नता और पुनर्संयोजन आवृत्ति',
      subtitle: defaultConceptFlowSubtitle,
    ),
    'c12_biology_hardy_weinberg_equilibrium': (
      title: 'हार्डी-वाइनबर्ग साम्यावस्था',
      subtitle: defaultConceptFlowSubtitle,
    ),
    'c12_biology_pedigree_analysis_rules': (
      title: 'वंशावली विश्लेषण के नियम',
      subtitle: defaultConceptFlowSubtitle,
    ),
    'c12_biology_central_dogma_transcription_to_translation': (
      title: 'केंद्रीय सिद्धांत: अनुलेखन से अनुवाद',
      subtitle: defaultConceptFlowSubtitle,
    ),
    'c12_biology_exponential_logistic_population_growth': (
      title: 'घातांकी और लॉजिस्टिक जनसंख्या वृद्धि',
      subtitle: defaultConceptFlowSubtitle,
    ),
  };
}
